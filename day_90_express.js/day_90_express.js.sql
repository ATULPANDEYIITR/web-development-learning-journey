/*
 * Express.js API Architecture: PostgreSQL Database
 *
 * PostgreSQL 14+
 *
 * Models:
 * - API applications
 * - Route definitions
 * - Middleware registrations
 * - Controllers
 * - Request execution records
 * - HTTP responses
 * - Error records
 * - Authentication policies
 * - Rate-limiting policies
 *
 * Includes:
 * - Relational integrity
 * - Constraints
 * - Indexes
 * - Triggers
 * - Functions
 * - Procedures
 * - Views
 * - Reporting queries
 * - Transaction examples
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS express_platform;

SET search_path TO express_platform, public;

-- =====================================================
-- 1. ENUM TYPES
-- =====================================================

CREATE TYPE http_method AS ENUM (
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE'
);

CREATE TYPE route_status AS ENUM (
    'ACTIVE',
    'DISABLED',
    'DEPRECATED'
);

CREATE TYPE middleware_scope AS ENUM (
    'APPLICATION',
    'ROUTER',
    'ROUTE',
    'ERROR'
);

CREATE TYPE middleware_status AS ENUM (
    'ENABLED',
    'DISABLED'
);

CREATE TYPE request_status AS ENUM (
    'RECEIVED',
    'PROCESSING',
    'COMPLETED',
    'FAILED'
);

CREATE TYPE controller_status AS ENUM (
    'ACTIVE',
    'INACTIVE'
);

-- =====================================================
-- 2. APPLICATIONS
-- =====================================================

CREATE TABLE applications (
    application_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_name VARCHAR(120) NOT NULL UNIQUE,

    environment VARCHAR(30) NOT NULL
        CHECK (
            environment IN (
                'development',
                'testing',
                'staging',
                'production'
            )
        ),

    base_path VARCHAR(255) NOT NULL DEFAULT '/',

    version VARCHAR(30) NOT NULL DEFAULT '1.0.0',

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (base_path LIKE '/%')
);

-- =====================================================
-- 3. CONTROLLERS
-- =====================================================

CREATE TABLE controllers (
    controller_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    controller_name VARCHAR(120) NOT NULL,

    module_path VARCHAR(255) NOT NULL,

    description TEXT,

    status controller_status NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (application_id, controller_name)
);

-- =====================================================
-- 4. ROUTE DEFINITIONS
-- =====================================================

CREATE TABLE api_routes (
    route_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    controller_id BIGINT
        REFERENCES controllers(controller_id)
        ON DELETE SET NULL,

    method http_method NOT NULL,

    route_path VARCHAR(500) NOT NULL,

    route_name VARCHAR(150) NOT NULL,

    description TEXT,

    status route_status NOT NULL DEFAULT 'ACTIVE',

    authentication_required BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (route_path LIKE '/%'),

    UNIQUE (
        application_id,
        method,
        route_path
    )
);

CREATE INDEX idx_api_routes_application
    ON api_routes(application_id, status);

CREATE INDEX idx_api_routes_controller
    ON api_routes(controller_id);

-- =====================================================
-- 5. MIDDLEWARE REGISTRY
-- =====================================================

CREATE TABLE middleware_registry (
    middleware_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    middleware_name VARCHAR(120) NOT NULL,

    middleware_scope middleware_scope NOT NULL,

    middleware_status middleware_status NOT NULL
        DEFAULT 'ENABLED',

    execution_order INTEGER NOT NULL
        CHECK (execution_order >= 0),

    description TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (
        application_id,
        middleware_name
    )
);

CREATE INDEX idx_middleware_execution
    ON middleware_registry(
        application_id,
        middleware_scope,
        execution_order
    )
    WHERE middleware_status = 'ENABLED';

-- =====================================================
-- 6. ROUTE-MIDDLEWARE ASSOCIATION
-- =====================================================

CREATE TABLE route_middleware (
    route_id BIGINT NOT NULL
        REFERENCES api_routes(route_id)
        ON DELETE CASCADE,

    middleware_id BIGINT NOT NULL
        REFERENCES middleware_registry(middleware_id)
        ON DELETE CASCADE,

    execution_order INTEGER NOT NULL
        CHECK (execution_order >= 0),

    PRIMARY KEY (
        route_id,
        middleware_id
    ),

    UNIQUE (
        route_id,
        execution_order
    )
);

-- =====================================================
-- 7. REQUEST EXECUTION RECORDS
-- =====================================================

CREATE TABLE request_logs (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    correlation_id UUID NOT NULL UNIQUE,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id),

    route_id BIGINT
        REFERENCES api_routes(route_id)
        ON DELETE SET NULL,

    method http_method NOT NULL,

    request_path VARCHAR(1000) NOT NULL,

    client_identifier VARCHAR(255),

    request_status request_status NOT NULL
        DEFAULT 'RECEIVED',

    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    duration_ms NUMERIC(12, 3),

    CHECK (
        duration_ms IS NULL OR duration_ms >= 0
    ),

    CHECK (
        completed_at IS NULL OR completed_at >= started_at
    )
);

CREATE INDEX idx_request_logs_application_time
    ON request_logs(application_id, started_at DESC);

CREATE INDEX idx_request_logs_status
    ON request_logs(request_status, started_at DESC);

CREATE INDEX idx_request_logs_route
    ON request_logs(route_id, started_at DESC);

-- =====================================================
-- 8. RESPONSE RECORDS
-- =====================================================

CREATE TABLE response_logs (
    response_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    request_id BIGINT NOT NULL UNIQUE
        REFERENCES request_logs(request_id)
        ON DELETE CASCADE,

    http_status SMALLINT NOT NULL
        CHECK (http_status BETWEEN 100 AND 599),

    content_type VARCHAR(150) NOT NULL DEFAULT 'application/json',

    response_bytes BIGINT NOT NULL DEFAULT 0
        CHECK (response_bytes >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_response_status
    ON response_logs(http_status, created_at DESC);

-- =====================================================
-- 9. ERROR REGISTRY
-- =====================================================

CREATE TABLE error_logs (
    error_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    request_id BIGINT NOT NULL
        REFERENCES request_logs(request_id)
        ON DELETE CASCADE,

    error_code VARCHAR(100) NOT NULL,

    error_message VARCHAR(1000) NOT NULL,

    error_category VARCHAR(50) NOT NULL
        CHECK (
            error_category IN (
                'VALIDATION',
                'AUTHENTICATION',
                'AUTHORIZATION',
                'NOT_FOUND',
                'CONFLICT',
                'RATE_LIMIT',
                'INTERNAL'
            )
        ),

    stack_trace TEXT,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_error_logs_category
    ON error_logs(error_category, occurred_at DESC);

-- =====================================================
-- 10. AUTHENTICATION POLICIES
-- =====================================================

CREATE TABLE authentication_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    policy_name VARCHAR(120) NOT NULL,

    authentication_type VARCHAR(30) NOT NULL
        CHECK (
            authentication_type IN (
                'BEARER',
                'JWT',
                'SESSION',
                'API_KEY'
            )
        ),

    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (
        application_id,
        policy_name
    )
);

-- =====================================================
-- 11. RATE-LIMITING POLICIES
-- =====================================================

CREATE TABLE rate_limit_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    policy_name VARCHAR(120) NOT NULL,

    window_seconds INTEGER NOT NULL
        CHECK (window_seconds > 0),

    max_requests INTEGER NOT NULL
        CHECK (max_requests > 0),

    is_enabled BOOLEAN NOT NULL DEFAULT TRUE,

    UNIQUE (
        application_id,
        policy_name
    )
);

-- =====================================================
-- 12. REQUEST STATE VALIDATION TRIGGER
-- =====================================================

CREATE OR REPLACE FUNCTION validate_request_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF TG_OP = 'UPDATE' THEN

        IF OLD.request_status IN ('COMPLETED', 'FAILED')
           AND NEW.request_status <> OLD.request_status THEN

            RAISE EXCEPTION
                'Terminal request state cannot be changed';
        END IF;

        IF NEW.request_status = 'COMPLETED'
           AND NEW.completed_at IS NULL THEN

            RAISE EXCEPTION
                'Completed request requires completed_at';
        END IF;

        IF NEW.request_status = 'FAILED'
           AND NEW.completed_at IS NULL THEN

            RAISE EXCEPTION
                'Failed request requires completed_at';
        END IF;

    END IF;

    IF NEW.completed_at IS NOT NULL
       AND NEW.duration_ms IS NULL THEN

        NEW.duration_ms :=
            EXTRACT(
                EPOCH FROM (
                    NEW.completed_at - NEW.started_at
                )
            ) * 1000;

    END IF;

    RETURN NEW;

END;
$$;

CREATE TRIGGER trg_validate_request_transition
BEFORE UPDATE ON request_logs
FOR EACH ROW
EXECUTE FUNCTION validate_request_transition();

-- =====================================================
-- 13. RESPONSE VALIDATION
-- =====================================================

CREATE OR REPLACE FUNCTION validate_response_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    current_status request_status;
BEGIN

    SELECT request_status
    INTO current_status
    FROM request_logs
    WHERE request_id = NEW.request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request does not exist';
    END IF;

    IF current_status NOT IN ('COMPLETED', 'FAILED') THEN
        RAISE EXCEPTION
            'Response cannot be recorded before request completion';
    END IF;

    RETURN NEW;

END;
$$;

CREATE TRIGGER trg_validate_response
BEFORE INSERT ON response_logs
FOR EACH ROW
EXECUTE FUNCTION validate_response_status();

-- =====================================================
-- 14. REQUEST COMPLETION PROCEDURE
-- =====================================================

CREATE OR REPLACE PROCEDURE complete_request(
    p_request_id BIGINT,
    p_http_status SMALLINT,
    p_response_bytes BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    new_status request_status;
BEGIN

    IF p_http_status < 100 OR p_http_status > 599 THEN
        RAISE EXCEPTION 'Invalid HTTP status';
    END IF;

    IF p_response_bytes < 0 THEN
        RAISE EXCEPTION 'Invalid response size';
    END IF;

    new_status :=
        CASE
            WHEN p_http_status >= 500 THEN 'FAILED'::request_status
            ELSE 'COMPLETED'::request_status
        END;

    UPDATE request_logs
    SET
        request_status = new_status,
        completed_at = NOW()
    WHERE request_id = p_request_id
      AND request_status = 'PROCESSING';

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Request does not exist or is not processing';
    END IF;

    INSERT INTO response_logs (
        request_id,
        http_status,
        response_bytes
    )
    VALUES (
        p_request_id,
        p_http_status,
        p_response_bytes
    );

    IF p_http_status >= 500 THEN

        INSERT INTO error_logs (
            request_id,
            error_code,
            error_message,
            error_category
        )
        VALUES (
            p_request_id,
            'INTERNAL_ERROR',
            'Server-side request failure',
            'INTERNAL'
        );

    END IF;

END;
$$;

-- =====================================================
-- 15. REQUEST CREATION FUNCTION
-- =====================================================

CREATE OR REPLACE FUNCTION create_request(
    p_application_id BIGINT,
    p_method http_method,
    p_path VARCHAR,
    p_route_id BIGINT DEFAULT NULL,
    p_client_identifier VARCHAR DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    new_request_id BIGINT;
BEGIN

    IF NOT EXISTS (
        SELECT 1
        FROM applications
        WHERE application_id = p_application_id
          AND is_active = TRUE
    ) THEN

        RAISE EXCEPTION 'Application is inactive or missing';

    END IF;

    IF p_route_id IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM api_routes
        WHERE route_id = p_route_id
          AND application_id = p_application_id
          AND status = 'ACTIVE'
          AND method = p_method
    ) THEN

        RAISE EXCEPTION
            'Route is not active or does not belong to application';

    END IF;

    INSERT INTO request_logs (
        correlation_id,
        application_id,
        route_id,
        method,
        request_path,
        client_identifier,
        request_status
    )
    VALUES (
        gen_random_uuid(),
        p_application_id,
        p_route_id,
        p_method,
        p_path,
        p_client_identifier,
        'PROCESSING'
    )
    RETURNING request_id INTO new_request_id;

    RETURN new_request_id;

END;
$$;

-- =====================================================
-- 16. ROUTE AND MIDDLEWARE CONFIGURATION VIEW
-- =====================================================

CREATE OR REPLACE VIEW route_configuration AS
SELECT
    a.application_name,
    r.route_id,
    r.method,
    r.route_path,
    r.route_name,
    r.status AS route_status,
    r.authentication_required,
    c.controller_name,
    m.middleware_name,
    rm.execution_order,
    m.middleware_scope,
    m.middleware_status
FROM api_routes r
JOIN applications a
    ON a.application_id = r.application_id
LEFT JOIN controllers c
    ON c.controller_id = r.controller_id
LEFT JOIN route_middleware rm
    ON rm.route_id = r.route_id
LEFT JOIN middleware_registry m
    ON m.middleware_id = rm.middleware_id;

-- =====================================================
-- 17. APPLICATION PERFORMANCE VIEW
-- =====================================================

CREATE OR REPLACE VIEW application_performance AS
SELECT
    a.application_id,
    a.application_name,
    COUNT(r.request_id) AS total_requests,

    COUNT(*) FILTER (
        WHERE r.request_status = 'COMPLETED'
    ) AS completed_requests,

    COUNT(*) FILTER (
        WHERE r.request_status = 'FAILED'
    ) AS failed_requests,

    ROUND(
        AVG(r.duration_ms),
        2
    ) AS average_duration_ms,

    MAX(r.duration_ms) AS maximum_duration_ms

FROM applications a
LEFT JOIN request_logs r
    ON r.application_id = a.application_id

GROUP BY
    a.application_id,
    a.application_name;

-- =====================================================
-- 18. SAMPLE APPLICATION
-- =====================================================

INSERT INTO applications (
    application_name,
    environment,
    base_path,
    version
)
VALUES (
    'Enterprise User API',
    'development',
    '/api',
    '1.0.0'
);

INSERT INTO controllers (
    application_id,
    controller_name,
    module_path,
    description
)
VALUES
(
    1,
    'UserController',
    'controllers/userController.js',
    'Handles user resource operations'
),
(
    1,
    'AdminController',
    'controllers/adminController.js',
    'Handles administrator operations'
);

INSERT INTO api_routes (
    application_id,
    controller_id,
    method,
    route_path,
    route_name,
    authentication_required
)
VALUES
(
    1,
    1,
    'GET',
    '/api/users',
    'listUsers',
    FALSE
),
(
    1,
    1,
    'POST',
    '/api/users',
    'createUser',
    FALSE
),
(
    1,
    1,
    'GET',
    '/api/users/:id',
    'getUser',
    FALSE
),
(
    1,
    1,
    'DELETE',
    '/api/users/:id',
    'deleteUser',
    TRUE
),
(
    1,
    2,
    'GET',
    '/admin/dashboard',
    'adminDashboard',
    TRUE
);

INSERT INTO middleware_registry (
    application_id,
    middleware_name,
    middleware_scope,
    execution_order,
    description
)
VALUES
(
    1,
    'requestId',
    'APPLICATION',
    1,
    'Generates request correlation identifiers'
),
(
    1,
    'securityHeaders',
    'APPLICATION',
    2,
    'Adds security-related response headers'
),
(
    1,
    'requestLogger',
    'APPLICATION',
    3,
    'Records request execution information'
),
(
    1,
    'authentication',
    'ROUTE',
    4,
    'Checks authentication credentials'
),
(
    1,
    'centralErrorHandler',
    'ERROR',
    5,
    'Transforms exceptions into HTTP responses'
);

INSERT INTO route_middleware (
    route_id,
    middleware_id,
    execution_order
)
SELECT
    r.route_id,
    m.middleware_id,
    m.execution_order
FROM api_routes r
CROSS JOIN middleware_registry m
WHERE r.application_id = 1
  AND m.application_id = 1
  AND m.middleware_scope = 'APPLICATION';

INSERT INTO route_middleware (
    route_id,
    middleware_id,
    execution_order
)
SELECT
    r.route_id,
    m.middleware_id,
    100
FROM api_routes r
JOIN middleware_registry m
    ON m.application_id = r.application_id
WHERE r.application_id = 1
  AND r.authentication_required = TRUE
  AND m.middleware_name = 'authentication';

INSERT INTO authentication_policies (
    application_id,
    policy_name,
    authentication_type
)
VALUES (
    1,
    'Administrator Bearer Authentication',
    'BEARER'
);

INSERT INTO rate_limit_policies (
    application_id,
    policy_name,
    window_seconds,
    max_requests
)
VALUES (
    1,
    'Default API Rate Limit',
    60,
    60
);

-- =====================================================
-- 19. SAMPLE REQUEST WORKFLOW
-- =====================================================

DO $$
DECLARE
    request_one BIGINT;
    request_two BIGINT;
    request_three BIGINT;
    request_four BIGINT;
BEGIN

    -- Successful GET request.
    request_one := create_request(
        1,
        'GET',
        '/api/users',
        1,
        'client-A'
    );

    CALL complete_request(
        request_one,
        200,
        1024
    );

    -- Successful resource creation.
    request_two := create_request(
        1,
        'POST',
        '/api/users',
        2,
        'client-A'
    );

    CALL complete_request(
        request_two,
        201,
        512
    );

    -- Validation failure.
    request_three := create_request(
        1,
        'POST',
        '/api/users',
        2,
        'client-B'
    );

    UPDATE request_logs
    SET
        request_status = 'FAILED',
        completed_at = NOW()
    WHERE request_id = request_three;

    INSERT INTO response_logs (
        request_id,
        http_status,
        response_bytes
    )
    VALUES (
        request_three,
        400,
        256
    );

    INSERT INTO error_logs (
        request_id,
        error_code,
        error_message,
        error_category
    )
    VALUES (
        request_three,
        'VALIDATION_ERROR',
        'Invalid email address',
        'VALIDATION'
    );

    -- Internal server failure.
    request_four := create_request(
        1,
        'GET',
        '/api/users',
        1,
        'client-C'
    );

    CALL complete_request(
        request_four,
        500,
        180
    );

END;
$$;

-- =====================================================
-- 20. RETRIEVAL QUERIES
-- =====================================================

-- Registered routes.
SELECT
    route_id,
    method,
    route_path,
    route_name,
    authentication_required,
    status
FROM api_routes
WHERE application_id = 1
ORDER BY route_id;

-- Middleware execution order.
SELECT
    middleware_name,
    middleware_scope,
    execution_order
FROM middleware_registry
WHERE application_id = 1
  AND middleware_status = 'ENABLED'
ORDER BY execution_order;

-- =====================================================
-- 21. CTE: REQUEST PERFORMANCE ANALYSIS
-- =====================================================

WITH request_metrics AS (
    SELECT
        application_id,
        request_status,
        COUNT(*) AS request_count,
        AVG(duration_ms) AS avg_duration
    FROM request_logs
    GROUP BY
        application_id,
        request_status
)
SELECT
    a.application_name,
    rm.request_status,
    rm.request_count,
    ROUND(rm.avg_duration, 2) AS avg_duration_ms
FROM request_metrics rm
JOIN applications a
    ON a.application_id = rm.application_id
ORDER BY
    a.application_name,
    rm.request_status;

-- =====================================================
-- 22. ERROR REPORTING
-- =====================================================

SELECT
    e.error_category,
    e.error_code,
    COUNT(*) AS occurrences,
    MAX(e.occurred_at) AS latest_occurrence
FROM error_logs e
JOIN request_logs r
    ON r.request_id = e.request_id
WHERE r.application_id = 1
GROUP BY
    e.error_category,
    e.error_code
ORDER BY occurrences DESC;

-- =====================================================
-- 23. ROUTE AUTHENTICATION AUDIT
-- =====================================================

SELECT
    route_path,
    method,
    authentication_required,
    CASE
        WHEN authentication_required THEN 'PROTECTED'
        ELSE 'PUBLIC'
    END AS access_classification
FROM api_routes
WHERE application_id = 1
ORDER BY route_path;

-- =====================================================
-- 24. MIDDLEWARE COVERAGE
-- =====================================================

SELECT
    r.route_path,
    r.method,
    COUNT(rm.middleware_id) AS middleware_count,
    COUNT(*) FILTER (
        WHERE m.middleware_scope = 'APPLICATION'
    ) AS application_middleware_count,
    COUNT(*) FILTER (
        WHERE m.middleware_name = 'authentication'
    ) AS authentication_middleware_count
FROM api_routes r
LEFT JOIN route_middleware rm
    ON rm.route_id = r.route_id
LEFT JOIN middleware_registry m
    ON m.middleware_id = rm.middleware_id
   AND m.middleware_status = 'ENABLED'
WHERE r.application_id = 1
GROUP BY
    r.route_id,
    r.route_path,
    r.method
ORDER BY r.route_id;

-- =====================================================
-- 25. APPLICATION PERFORMANCE REPORT
-- =====================================================

SELECT *
FROM application_performance;

-- =====================================================
-- 26. TRANSACTION AND ROLLBACK EXAMPLE
-- =====================================================

SAVEPOINT before_test_configuration;

INSERT INTO rate_limit_policies (
    application_id,
    policy_name,
    window_seconds,
    max_requests
)
VALUES (
    1,
    'Temporary Test Policy',
    30,
    10
);

-- Remove temporary configuration without affecting
-- the permanent application configuration.
ROLLBACK TO SAVEPOINT before_test_configuration;

-- =====================================================
-- 27. VALIDATION REPORT
-- =====================================================

SELECT
    r.route_id,
    r.route_path,
    CASE
        WHEN a.is_active = FALSE THEN 'APPLICATION_DISABLED'
        WHEN r.status <> 'ACTIVE' THEN 'ROUTE_NOT_ACTIVE'
        WHEN r.authentication_required
             AND NOT EXISTS (
                 SELECT 1
                 FROM authentication_policies p
                 WHERE p.application_id = r.application_id
                   AND p.is_enabled = TRUE
             )
            THEN 'AUTHENTICATION_POLICY_MISSING'
        ELSE 'ELIGIBLE'
    END AS route_configuration_status
FROM api_routes r
JOIN applications a
    ON a.application_id = r.application_id
WHERE r.application_id = 1
ORDER BY r.route_id;

COMMIT;
