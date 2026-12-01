/*
===============================================================
API VALIDATION AND REQUEST GOVERNANCE
PostgreSQL 15+

Features:
- Request schemas
- Schema field definitions
- Request records
- Validated field values
- Sanitization results
- Validation errors
- Cross-field rules
- Request lifecycle
- Structured API responses
- Database-level constraints
- Triggers
- Validation functions
- Eligibility evaluation
- Reporting and aggregation
===============================================================
*/

-- ============================================================
-- 1. DATABASE SCHEMA
-- ============================================================

CREATE SCHEMA IF NOT EXISTS api_governance;

SET search_path TO api_governance, public;


-- ============================================================
-- 2. ENUM TYPES
-- ============================================================

CREATE TYPE request_state AS ENUM (
    'received',
    'validating',
    'validated',
    'rejected',
    'persisted'
);

CREATE TYPE field_type AS ENUM (
    'string',
    'integer',
    'number',
    'boolean'
);

CREATE TYPE validation_severity AS ENUM (
    'error',
    'warning'
);


-- ============================================================
-- 3. REQUEST SCHEMAS
-- ============================================================

CREATE TABLE request_schemas (
    schema_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    schema_name VARCHAR(100) NOT NULL UNIQUE,

    version INTEGER NOT NULL DEFAULT 1,

    reject_unknown_fields BOOLEAN NOT NULL DEFAULT TRUE,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_schema_version
        CHECK (version > 0)
);


-- ============================================================
-- 4. SCHEMA FIELD DEFINITIONS
-- ============================================================

CREATE TABLE schema_fields (
    field_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    schema_id BIGINT NOT NULL
        REFERENCES request_schemas(schema_id)
        ON DELETE CASCADE,

    field_name VARCHAR(100) NOT NULL,

    data_type field_type NOT NULL,

    required BOOLEAN NOT NULL DEFAULT TRUE,

    nullable BOOLEAN NOT NULL DEFAULT FALSE,

    minimum_value NUMERIC,

    maximum_value NUMERIC,

    minimum_length INTEGER,

    maximum_length INTEGER,

    regex_pattern TEXT,

    allowed_values TEXT[] NOT NULL DEFAULT '{}',

    sanitizer_name VARCHAR(50),

    CONSTRAINT unique_schema_field
        UNIQUE (schema_id, field_name),

    CONSTRAINT valid_numeric_range
        CHECK (
            minimum_value IS NULL
            OR maximum_value IS NULL
            OR minimum_value <= maximum_value
        ),

    CONSTRAINT valid_string_range
        CHECK (
            minimum_length IS NULL
            OR maximum_length IS NULL
            OR minimum_length <= maximum_length
        ),

    CONSTRAINT valid_field_name
        CHECK (field_name ~ '^[a-zA-Z][a-zA-Z0-9_]{0,99}$')
);


-- ============================================================
-- 5. REQUEST REGISTRY
-- ============================================================

CREATE TABLE api_requests (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    schema_id BIGINT NOT NULL
        REFERENCES request_schemas(schema_id),

    request_method VARCHAR(10) NOT NULL DEFAULT 'POST',

    endpoint VARCHAR(255) NOT NULL,

    content_type VARCHAR(100) NOT NULL DEFAULT 'application/json',

    source_ip INET,

    state request_state NOT NULL DEFAULT 'received',

    payload JSONB NOT NULL,

    validated_payload JSONB,

    http_status SMALLINT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_http_method
        CHECK (
            request_method IN (
                'GET', 'POST', 'PUT',
                'PATCH', 'DELETE'
            )
        ),

    CONSTRAINT valid_http_status
        CHECK (
            http_status IS NULL
            OR http_status BETWEEN 100 AND 599
        ),

    CONSTRAINT valid_endpoint
        CHECK (
            endpoint ~ '^/[A-Za-z0-9/_-]*$'
        ),

    CONSTRAINT valid_request_payload
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT valid_completed_request
        CHECK (
            state NOT IN ('persisted', 'rejected')
            OR completed_at IS NOT NULL
        )
);


-- ============================================================
-- 6. VALIDATION ERRORS
-- ============================================================

CREATE TABLE validation_errors (
    error_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id UUID NOT NULL
        REFERENCES api_requests(request_id)
        ON DELETE CASCADE,

    field_name VARCHAR(100) NOT NULL,

    error_code VARCHAR(50) NOT NULL,

    severity validation_severity NOT NULL DEFAULT 'error',

    error_message VARCHAR(500) NOT NULL,

    rejected_value JSONB,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ============================================================
-- 7. VALIDATION AUDIT
-- ============================================================

CREATE TABLE validation_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id UUID NOT NULL
        REFERENCES api_requests(request_id)
        ON DELETE CASCADE,

    previous_state request_state,

    new_state request_state NOT NULL,

    event_description VARCHAR(500) NOT NULL,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- ============================================================
-- 8. VALIDATED ENTITY STORAGE
-- ============================================================

CREATE TABLE registered_users (
    user_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    request_id UUID NOT NULL UNIQUE
        REFERENCES api_requests(request_id),

    username VARCHAR(30) NOT NULL UNIQUE,

    email VARCHAR(254) NOT NULL UNIQUE,

    age INTEGER NOT NULL,

    role VARCHAR(20) NOT NULL DEFAULT 'user',

    website TEXT,

    bio VARCHAR(500),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_username
        CHECK (username ~ '^[a-z0-9_]{3,30}$'),

    CONSTRAINT valid_email
        CHECK (
            email ~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
        ),

    CONSTRAINT valid_user_age
        CHECK (age BETWEEN 18 AND 120),

    CONSTRAINT valid_user_role
        CHECK (role IN ('user', 'editor', 'admin'))
);


-- ============================================================
-- 9. INDEXES
-- ============================================================

CREATE INDEX idx_api_requests_schema_created
    ON api_requests(schema_id, created_at DESC);

CREATE INDEX idx_api_requests_state
    ON api_requests(state, created_at DESC);

CREATE INDEX idx_api_requests_payload
    ON api_requests USING GIN(payload);

CREATE INDEX idx_validation_errors_request
    ON validation_errors(request_id);

CREATE INDEX idx_validation_errors_code
    ON validation_errors(error_code, created_at DESC);

CREATE INDEX idx_validation_audit_request
    ON validation_audit(request_id, occurred_at);


-- ============================================================
-- 10. REQUEST STATE TRANSITION TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION enforce_request_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF TG_OP = 'INSERT' THEN

        IF NEW.state <> 'received' THEN
            RAISE EXCEPTION
                'New requests must begin in received state.';
        END IF;

        RETURN NEW;
    END IF;

    IF NEW.state = OLD.state THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.state = 'received' AND NEW.state = 'validating')
        OR
        (OLD.state = 'validating' AND NEW.state = 'validated')
        OR
        (OLD.state = 'validating' AND NEW.state = 'rejected')
        OR
        (OLD.state = 'validated' AND NEW.state = 'persisted')
        OR
        (OLD.state = 'validated' AND NEW.state = 'rejected')
    ) THEN

        RAISE EXCEPTION
            'Invalid request transition: % -> %',
            OLD.state,
            NEW.state;
    END IF;

    IF NEW.state IN ('persisted', 'rejected') THEN
        NEW.completed_at := COALESCE(
            NEW.completed_at,
            NOW()
        );
    END IF;

    RETURN NEW;
END;
$$;


CREATE TRIGGER trg_request_transition
BEFORE INSERT OR UPDATE OF state
ON api_requests
FOR EACH ROW
EXECUTE FUNCTION enforce_request_transition();


-- ============================================================
-- 11. REQUEST AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_request_state()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF TG_OP = 'INSERT' THEN

        INSERT INTO validation_audit (
            request_id,
            previous_state,
            new_state,
            event_description
        )
        VALUES (
            NEW.request_id,
            NULL,
            NEW.state,
            'Request received'
        );

    ELSIF OLD.state IS DISTINCT FROM NEW.state THEN

        INSERT INTO validation_audit (
            request_id,
            previous_state,
            new_state,
            event_description
        )
        VALUES (
            NEW.request_id,
            OLD.state,
            NEW.state,
            'Request state changed'
        );

    END IF;

    RETURN NEW;
END;
$$;


CREATE TRIGGER trg_request_audit
AFTER INSERT OR UPDATE OF state
ON api_requests
FOR EACH ROW
EXECUTE FUNCTION audit_request_state();


-- ============================================================
-- 12. STRING SANITIZATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION sanitize_string(
    input_value TEXT
)
RETURNS TEXT
LANGUAGE SQL
IMMUTABLE
STRICT
AS $$
    SELECT BTRIM(
        REGEXP_REPLACE(
            NORMALIZE(input_value, NFKC),
            '[[:cntrl:]]',
            '',
            'g'
        )
    );
$$;


-- ============================================================
-- 13. EMAIL VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION is_valid_email(
    input_email TEXT
)
RETURNS BOOLEAN
LANGUAGE SQL
IMMUTABLE
STRICT
AS $$
    SELECT
        LENGTH(input_email) <= 254
        AND input_email ~
        '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$';
$$;


-- ============================================================
-- 14. FIELD VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_field(
    field_definition schema_fields,
    input_value JSONB
)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    text_value TEXT;
    numeric_value NUMERIC;
    input_type TEXT;
BEGIN

    IF input_value IS NULL THEN
        RETURN 'MISSING_VALUE';
    END IF;

    IF input_value = 'null'::JSONB THEN

        IF field_definition.nullable THEN
            RETURN NULL;
        END IF;

        RETURN 'NULL_NOT_ALLOWED';
    END IF;

    input_type := jsonb_typeof(input_value);

    CASE field_definition.data_type

        WHEN 'string' THEN

            IF input_type <> 'string' THEN
                RETURN 'INVALID_TYPE';
            END IF;

            text_value := input_value #>> '{}';

            IF field_definition.minimum_length IS NOT NULL
               AND LENGTH(text_value) <
                   field_definition.minimum_length THEN
                RETURN 'MINIMUM_LENGTH';
            END IF;

            IF field_definition.maximum_length IS NOT NULL
               AND LENGTH(text_value) >
                   field_definition.maximum_length THEN
                RETURN 'MAXIMUM_LENGTH';
            END IF;

            IF field_definition.regex_pattern IS NOT NULL
               AND text_value !~ field_definition.regex_pattern THEN
                RETURN 'INVALID_FORMAT';
            END IF;

            IF CARDINALITY(field_definition.allowed_values) > 0
               AND NOT (
                   text_value = ANY(field_definition.allowed_values)
               ) THEN
                RETURN 'INVALID_ENUM';
            END IF;

        WHEN 'integer' THEN

            IF input_type <> 'number'
               OR input_value::TEXT !~ '^-?[0-9]+$' THEN
                RETURN 'INVALID_TYPE';
            END IF;

            numeric_value := (input_value #>> '{}')::NUMERIC;

            IF field_definition.minimum_value IS NOT NULL
               AND numeric_value < field_definition.minimum_value THEN
                RETURN 'OUT_OF_RANGE';
            END IF;

            IF field_definition.maximum_value IS NOT NULL
               AND numeric_value > field_definition.maximum_value THEN
                RETURN 'OUT_OF_RANGE';
            END IF;

        WHEN 'number' THEN

            IF input_type <> 'number' THEN
                RETURN 'INVALID_TYPE';
            END IF;

            numeric_value := (input_value #>> '{}')::NUMERIC;

            IF field_definition.minimum_value IS NOT NULL
               AND numeric_value < field_definition.minimum_value THEN
                RETURN 'OUT_OF_RANGE';
            END IF;

            IF field_definition.maximum_value IS NOT NULL
               AND numeric_value > field_definition.maximum_value THEN
                RETURN 'OUT_OF_RANGE';
            END IF;

        WHEN 'boolean' THEN

            IF input_type <> 'boolean' THEN
                RETURN 'INVALID_TYPE';
            END IF;

    END CASE;

    RETURN NULL;
END;
$$;


-- ============================================================
-- 15. COMPLETE REQUEST VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_api_request(
    target_request UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    request_record api_requests%ROWTYPE;
    field_record schema_fields%ROWTYPE;

    validation_code TEXT;
    validation_count INTEGER := 0;

    validated_data JSONB := '{}'::JSONB;
    sanitized_value TEXT;
BEGIN

    SELECT *
    INTO request_record
    FROM api_requests
    WHERE request_id = target_request
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request not found: %', target_request;
    END IF;

    IF request_record.state <> 'received' THEN
        RAISE EXCEPTION
            'Request cannot be validated from state %',
            request_record.state;
    END IF;

    IF OCTET_LENGTH(request_record.payload::TEXT) > 16384 THEN

        UPDATE api_requests
        SET state = 'validating'
        WHERE request_id = target_request;

        INSERT INTO validation_errors (
            request_id,
            field_name,
            error_code,
            error_message
        )
        VALUES (
            target_request,
            '$',
            'PAYLOAD_TOO_LARGE',
            'Request exceeds the maximum permitted size.'
        );

        UPDATE api_requests
        SET state = 'rejected',
            http_status = 413
        WHERE request_id = target_request;

        RETURN jsonb_build_object(
            'success', FALSE,
            'error', 'PAYLOAD_TOO_LARGE'
        );
    END IF;

    UPDATE api_requests
    SET state = 'validating'
    WHERE request_id = target_request;

    -- Unknown field detection.
    IF (
        SELECT reject_unknown_fields
        FROM request_schemas
        WHERE schema_id = request_record.schema_id
    ) THEN

        INSERT INTO validation_errors (
            request_id,
            field_name,
            error_code,
            error_message,
            rejected_value
        )
        SELECT
            target_request,
            item.key,
            'UNKNOWN_FIELD',
            'Field is not declared in the schema.',
            item.value
        FROM jsonb_each(request_record.payload) AS item
        WHERE NOT EXISTS (
            SELECT 1
            FROM schema_fields sf
            WHERE sf.schema_id = request_record.schema_id
              AND sf.field_name = item.key
        );

    END IF;

    -- Evaluate each declared schema field.
    FOR field_record IN
        SELECT *
        FROM schema_fields
        WHERE schema_id = request_record.schema_id
        ORDER BY field_id
    LOOP

        IF NOT request_record.payload ? field_record.field_name THEN

            IF field_record.required THEN

                INSERT INTO validation_errors (
                    request_id,
                    field_name,
                    error_code,
                    error_message
                )
                VALUES (
                    target_request,
                    field_record.field_name,
                    'REQUIRED',
                    'Required field is missing.'
                );

            END IF;

            CONTINUE;
        END IF;

        validation_code := validate_field(
            field_record,
            request_record.payload -> field_record.field_name
        );

        IF validation_code IS NOT NULL THEN

            INSERT INTO validation_errors (
                request_id,
                field_name,
                error_code,
                error_message,
                rejected_value
            )
            VALUES (
                target_request,
                field_record.field_name,
                validation_code,
                'Field validation failed.',
                request_record.payload -> field_record.field_name
            );

            CONTINUE;
        END IF;

        -- Apply explicitly configured sanitizers.
        IF field_record.data_type = 'string' THEN

            sanitized_value := request_record.payload
                ->> field_record.field_name;

            IF field_record.sanitizer_name IN (
                'trim',
                'lowercase'
            ) THEN

                sanitized_value := sanitize_string(sanitized_value);

                IF field_record.sanitizer_name = 'lowercase' THEN
                    sanitized_value := LOWER(sanitized_value);
                END IF;

                validated_data := validated_data ||
                    jsonb_build_object(
                        field_record.field_name,
                        sanitized_value
                    );

            ELSE

                validated_data := validated_data ||
                    jsonb_build_object(
                        field_record.field_name,
                        request_record.payload
                            -> field_record.field_name
                    );

            END IF;

        ELSE

            validated_data := validated_data ||
                jsonb_build_object(
                    field_record.field_name,
                    request_record.payload
                        -> field_record.field_name
                );

        END IF;

    END LOOP;

    SELECT COUNT(*)
    INTO validation_count
    FROM validation_errors
    WHERE request_id = target_request
      AND severity = 'error';

    IF validation_count > 0 THEN

        UPDATE api_requests
        SET state = 'rejected',
            http_status = 422
        WHERE request_id = target_request;

        RETURN jsonb_build_object(
            'success', FALSE,
            'error', 'VALIDATION_FAILED',
            'details', (
                SELECT COALESCE(
                    jsonb_agg(
                        jsonb_build_object(
                            'field', field_name,
                            'code', error_code,
                            'message', error_message
                        )
                    ),
                    '[]'::JSONB
                )
                FROM validation_errors
                WHERE request_id = target_request
            )
        );
    END IF;

    UPDATE api_requests
    SET state = 'validated',
        http_status = 200,
        validated_payload = validated_data
    WHERE request_id = target_request;

    RETURN jsonb_build_object(
        'success', TRUE,
        'data', validated_data
    );

END;
$$;


-- ============================================================
-- 16. USER PERSISTENCE PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE persist_validated_user(
    target_request UUID
)
LANGUAGE plpgsql
AS $$
DECLARE
    request_record api_requests%ROWTYPE;
    user_data JSONB;
BEGIN

    SELECT *
    INTO request_record
    FROM api_requests
    WHERE request_id = target_request
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request does not exist.';
    END IF;

    IF request_record.state <> 'validated' THEN
        RAISE EXCEPTION
            'Only validated requests can be persisted.';
    END IF;

    user_data := request_record.validated_payload;

    INSERT INTO registered_users (
        request_id,
        username,
        email,
        age,
        role,
        website,
        bio
    )
    VALUES (
        target_request,
        LOWER(sanitize_string(user_data ->> 'username')),
        LOWER(sanitize_string(user_data ->> 'email')),
        (user_data ->> 'age')::INTEGER,
        user_data ->> 'role',
        user_data ->> 'website',
        user_data ->> 'bio'
    );

    UPDATE api_requests
    SET state = 'persisted',
        http_status = 201
    WHERE request_id = target_request;

END;
$$;


-- ============================================================
-- 17. SAMPLE SCHEMA CONFIGURATION
-- ============================================================

INSERT INTO request_schemas (
    schema_name,
    version,
    reject_unknown_fields
)
VALUES (
    'CreateUser',
    1,
    TRUE
)
ON CONFLICT (schema_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    minimum_length,
    maximum_length,
    sanitizer_name
)
SELECT
    schema_id,
    'username',
    'string',
    TRUE,
    3,
    30,
    'lowercase'
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    minimum_length,
    maximum_length,
    sanitizer_name
)
SELECT
    schema_id,
    'email',
    'string',
    TRUE,
    5,
    254,
    'lowercase'
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    minimum_value,
    maximum_value
)
SELECT
    schema_id,
    'age',
    'integer',
    TRUE,
    18,
    120
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    minimum_length,
    maximum_length,
    allowed_values
)
SELECT
    schema_id,
    'role',
    'string',
    TRUE,
    1,
    20,
    ARRAY['user', 'editor', 'admin']
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    nullable,
    minimum_length,
    maximum_length,
    sanitizer_name
)
SELECT
    schema_id,
    'website',
    'string',
    FALSE,
    FALSE,
    1,
    2048,
    'trim'
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


INSERT INTO schema_fields (
    schema_id,
    field_name,
    data_type,
    required,
    minimum_length,
    maximum_length,
    sanitizer_name
)
SELECT
    schema_id,
    'bio',
    'string',
    FALSE,
    0,
    500,
    'trim'
FROM request_schemas
WHERE schema_name = 'CreateUser'
ON CONFLICT (schema_id, field_name) DO NOTHING;


-- ============================================================
-- 18. SAMPLE API REQUESTS
-- ============================================================

INSERT INTO api_requests (
    schema_id,
    endpoint,
    payload
)
SELECT
    schema_id,
    '/api/users',
    '{
        "username": "Atul_Dev",
        "email": "atul@example.com",
        "age": 33,
        "role": "user",
        "bio": "Enterprise application developer"
    }'::JSONB
FROM request_schemas
WHERE schema_name = 'CreateUser';


INSERT INTO api_requests (
    schema_id,
    endpoint,
    payload
)
SELECT
    schema_id,
    '/api/users',
    '{
        "username": "ab",
        "email": "invalid-email",
        "age": 15,
        "role": "superuser",
        "isAdmin": true
    }'::JSONB
FROM request_schemas
WHERE schema_name = 'CreateUser';


INSERT INTO api_requests (
    schema_id,
    endpoint,
    payload
)
SELECT
    schema_id,
    '/api/users',
    '{
        "username": "valid_user",
        "email": "valid@example.com",
        "age": 25,
        "role": "user",
        "website": null
    }'::JSONB
FROM request_schemas
WHERE schema_name = 'CreateUser';


-- ============================================================
-- 19. PROCESS REQUESTS
-- ============================================================

DO $$
DECLARE
    current_request UUID;
BEGIN

    FOR current_request IN
        SELECT request_id
        FROM api_requests
        WHERE state = 'received'
        ORDER BY created_at
    LOOP

        PERFORM validate_api_request(current_request);

    END LOOP;

END;
$$;


-- ============================================================
-- 20. PERSIST VALIDATED REQUESTS
-- ============================================================

DO $$
DECLARE
    current_request UUID;
BEGIN

    FOR current_request IN
        SELECT request_id
        FROM api_requests
        WHERE state = 'validated'
        ORDER BY created_at
    LOOP

        CALL persist_validated_user(current_request);

    END LOOP;

END;
$$;


-- ============================================================
-- 21. VALIDATION RESULT VIEW
-- ============================================================

CREATE OR REPLACE VIEW request_validation_report AS
SELECT
    r.request_id,
    s.schema_name,
    s.version AS schema_version,
    r.endpoint,
    r.state,
    r.http_status,
    r.created_at,
    r.completed_at,

    COUNT(e.error_id) AS total_errors,

    COUNT(e.error_id) FILTER (
        WHERE e.severity = 'error'
    ) AS blocking_errors,

    COALESCE(
        JSONB_AGG(
            JSONB_BUILD_OBJECT(
                'field', e.field_name,
                'code', e.error_code,
                'message', e.error_message
            )
        ) FILTER (
            WHERE e.error_id IS NOT NULL
        ),
        '[]'::JSONB
    ) AS errors

FROM api_requests r

JOIN request_schemas s
    ON s.schema_id = r.schema_id

LEFT JOIN validation_errors e
    ON e.request_id = r.request_id

GROUP BY
    r.request_id,
    s.schema_name,
    s.version,
    r.endpoint,
    r.state,
    r.http_status,
    r.created_at,
    r.completed_at;


-- ============================================================
-- 22. ELIGIBILITY DETERMINATION
-- ============================================================

CREATE OR REPLACE FUNCTION is_request_persistable(
    target_request UUID
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT
        r.state = 'validated'
        AND r.validated_payload IS NOT NULL
        AND NOT EXISTS (
            SELECT 1
            FROM validation_errors e
            WHERE e.request_id = r.request_id
              AND e.severity = 'error'
        )
    FROM api_requests r
    WHERE r.request_id = target_request;
$$;


-- ============================================================
-- 23. RETRIEVAL QUERIES
-- ============================================================

-- Retrieve request states.
SELECT
    request_id,
    endpoint,
    state,
    http_status,
    created_at
FROM api_requests
ORDER BY created_at DESC;


-- Retrieve rejected requests.
SELECT
    request_id,
    payload,
    state
FROM api_requests
WHERE state = 'rejected';


-- Retrieve field-level errors.
SELECT
    request_id,
    field_name,
    error_code,
    error_message
FROM validation_errors
ORDER BY created_at DESC;


-- Retrieve persisted users.
SELECT
    user_id,
    username,
    email,
    age,
    role
FROM registered_users;


-- ============================================================
-- 24. VALIDATION AND AGGREGATION QUERIES
-- ============================================================

-- Count requests by lifecycle state.
SELECT
    state,
    COUNT(*) AS request_count
FROM api_requests
GROUP BY state
ORDER BY state;


-- Error frequency by validation code.
SELECT
    error_code,
    COUNT(*) AS occurrences
FROM validation_errors
GROUP BY error_code
ORDER BY occurrences DESC;


-- Validation success and rejection rates.
SELECT
    COUNT(*) AS total_requests,

    COUNT(*) FILTER (
        WHERE state IN ('validated', 'persisted')
    ) AS accepted_requests,

    COUNT(*) FILTER (
        WHERE state = 'rejected'
    ) AS rejected_requests,

    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE state = 'rejected'
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS rejection_percentage

FROM api_requests;


-- ============================================================
-- 25. COMMON TABLE EXPRESSION: ERROR ANALYSIS
-- ============================================================

WITH request_errors AS (

    SELECT
        request_id,
        COUNT(*) AS error_count
    FROM validation_errors
    WHERE severity = 'error'
    GROUP BY request_id

),

request_summary AS (

    SELECT
        r.request_id,
        r.state,
        COALESCE(e.error_count, 0) AS error_count
    FROM api_requests r
    LEFT JOIN request_errors e
        ON e.request_id = r.request_id

)

SELECT
    state,
    COUNT(*) AS total_requests,
    AVG(error_count)::NUMERIC(10, 2) AS average_errors
FROM request_summary
GROUP BY state;


-- ============================================================
-- 26. ELIGIBILITY REPORT
-- ============================================================

SELECT
    request_id,
    state,
    is_request_persistable(request_id) AS persistable
FROM api_requests
ORDER BY created_at;


-- ============================================================
-- 27. JSONB FIELD RETRIEVAL
-- ============================================================

SELECT
    request_id,
    payload ->> 'username' AS submitted_username,
    payload ->> 'email' AS submitted_email,
    payload ->> 'age' AS submitted_age
FROM api_requests;


-- ============================================================
-- 28. TRANSACTIONAL FAILURE DEMONSTRATION
-- ============================================================

-- An invalid state transition must fail.
-- The exception is contained by the PL/pgSQL subtransaction.

DO $$
DECLARE
    target UUID;
BEGIN

    SELECT request_id
    INTO target
    FROM api_requests
    ORDER BY created_at
    LIMIT 1;

    BEGIN

        UPDATE api_requests
        SET state = 'received'
        WHERE request_id = target;

    EXCEPTION WHEN OTHERS THEN

        RAISE NOTICE
            'Expected transition rejection: %',
            SQLERRM;

    END;

END;
$$;


-- ============================================================
-- 29. DUPLICATE EMAIL FAILURE DEMONSTRATION
-- ============================================================

DO $$
BEGIN

    BEGIN

        INSERT INTO registered_users (
            request_id,
            username,
            email,
            age,
            role
        )
        SELECT
            request_id,
            'another_user',
            'atul@example.com',
            25,
            'user'
        FROM api_requests
        WHERE state = 'persisted'
        LIMIT 1;

    EXCEPTION WHEN unique_violation THEN

        RAISE NOTICE
            'Duplicate email correctly rejected.';

    END;

END;
$$;


-- ============================================================
-- 30. DATABASE GOVERNANCE REPORT
-- ============================================================

SELECT
    schema_name,
    version,
    active,
    reject_unknown_fields
FROM request_schemas;


SELECT
    s.schema_name,
    f.field_name,
    f.data_type,
    f.required,
    f.nullable,
    f.minimum_value,
    f.maximum_value,
    f.minimum_length,
    f.maximum_length,
    f.allowed_values
FROM schema_fields f
JOIN request_schemas s
    ON s.schema_id = f.schema_id
ORDER BY s.schema_name, f.field_name;


SELECT
    request_id,
    previous_state,
    new_state,
    event_description,
    occurred_at
FROM validation_audit
ORDER BY occurred_at DESC;


-- ============================================================
-- 31. SECURITY NOTES
-- ============================================================

-- Production deployments should:
-- 1. Use a restricted database role.
-- 2. Grant EXECUTE on approved validation functions.
-- 3. Avoid granting direct INSERT/UPDATE on sensitive tables.
-- 4. Parameterize application SQL statements.
-- 5. Avoid storing passwords or authentication secrets in payloads.
-- 6. Restrict access to source IP and rejected-value audit data.
-- 7. Apply retention policies to request and error logs.
-- 8. Use an application-level JSON Schema implementation for
--    advanced nested structures and schema versioning.
-- 9. Use transaction boundaries for validation and persistence.
-- 10. Enforce concurrent uniqueness with database constraints.
