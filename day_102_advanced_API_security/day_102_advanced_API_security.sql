-- ============================================================
-- ADVANCED API SECURITY MANAGEMENT SYSTEM
-- PostgreSQL 15+
--
-- Domain:
--   API clients
--   Credential lifecycle
--   Secret rotation and revocation
--   Authentication events
--   Scope-based authorization
--   Rate limiting
--   Request validation
--   Replay protection
--   API abuse prevention
--   Idempotency
--   Security policies
--   Audit records
--   Security reporting
--
-- Important:
--   Raw API secrets are never stored.
--   Store only keyed fingerprints or externally managed
--   secret references.
--   Request signature verification belongs in the trusted
--   application or gateway cryptographic layer.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS api_security;

SET search_path TO api_security, public;

-- ============================================================
-- 1. DOMAIN TYPES
-- ============================================================

CREATE TYPE credential_status AS ENUM (
    'ACTIVE',
    'ROTATION_PENDING',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE request_status AS ENUM (
    'RECEIVED',
    'AUTHENTICATED',
    'AUTHORIZED',
    'ACCEPTED',
    'REJECTED',
    'RATE_LIMITED',
    'BLOCKED',
    'COMPLETED'
);

CREATE TYPE security_event_type AS ENUM (
    'AUTH_SUCCESS',
    'AUTH_FAILURE',
    'AUTHORIZATION_FAILURE',
    'RATE_LIMIT',
    'INVALID_INPUT',
    'REPLAY_DETECTED',
    'SECRET_ROTATED',
    'SECRET_REVOKED',
    'ABUSE_DETECTED',
    'IP_BLOCKED',
    'REQUEST_ACCEPTED',
    'REQUEST_REJECTED'
);

CREATE TYPE rate_limit_algorithm AS ENUM (
    'FIXED_WINDOW',
    'SLIDING_WINDOW',
    'TOKEN_BUCKET'
);

CREATE TYPE abuse_severity AS ENUM (
    'LOW',
    'MEDIUM',
    'HIGH',
    'CRITICAL'
);

-- ============================================================
-- 2. API CLIENTS
-- ============================================================

CREATE TABLE api_clients (
    client_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_code VARCHAR(64) NOT NULL UNIQUE,

    client_name VARCHAR(150) NOT NULL,

    environment VARCHAR(20) NOT NULL
        CHECK (
            environment IN (
                'DEVELOPMENT',
                'STAGING',
                'PRODUCTION'
            )
        ),

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (client_code ~ '^[A-Za-z0-9_-]{3,64}$'),

    CHECK (LENGTH(TRIM(client_name)) > 0)
);

-- ============================================================
-- 3. API CREDENTIALS
-- ============================================================

CREATE TABLE api_credentials (
    credential_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id),

    key_prefix VARCHAR(16) NOT NULL,

    secret_fingerprint VARCHAR(128) NOT NULL,

    secret_version INTEGER NOT NULL DEFAULT 1
        CHECK (secret_version > 0),

    status credential_status NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ,

    rotated_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    UNIQUE (client_id, secret_version),

    CHECK (key_prefix ~ '^[A-Za-z0-9_-]{4,16}$'),

    CHECK (LENGTH(secret_fingerprint) >= 32),

    CHECK (expires_at IS NULL OR expires_at > created_at),

    CHECK (
        (status = 'REVOKED' AND revoked_at IS NOT NULL)
        OR
        (status <> 'REVOKED' AND revoked_at IS NULL)
    )
);

CREATE UNIQUE INDEX one_active_credential_per_version
ON api_credentials(client_id, secret_version);

CREATE INDEX idx_credentials_client_status
ON api_credentials(client_id, status);

CREATE INDEX idx_credentials_expiry
ON api_credentials(expires_at)
WHERE status = 'ACTIVE';

-- ============================================================
-- 4. API SCOPES
-- ============================================================

CREATE TABLE api_scopes (
    scope_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    scope_code VARCHAR(100) NOT NULL UNIQUE,

    description TEXT NOT NULL,

    CHECK (scope_code ~ '^[a-z][a-z0-9:_-]{2,99}$')
);

CREATE TABLE client_scopes (
    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id),

    scope_id BIGINT NOT NULL
        REFERENCES api_scopes(scope_id),

    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    granted_by VARCHAR(100) NOT NULL,

    PRIMARY KEY (client_id, scope_id)
);

CREATE INDEX idx_client_scopes_scope
ON client_scopes(scope_id, client_id);

-- ============================================================
-- 5. API SECURITY POLICIES
-- ============================================================

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(120) NOT NULL UNIQUE,

    environment VARCHAR(20) NOT NULL,

    rate_algorithm rate_limit_algorithm NOT NULL,

    requests_per_window INTEGER NOT NULL
        CHECK (requests_per_window > 0),

    window_seconds INTEGER NOT NULL
        CHECK (window_seconds > 0),

    burst_limit INTEGER NOT NULL
        CHECK (burst_limit > 0),

    max_body_bytes INTEGER NOT NULL
        CHECK (max_body_bytes BETWEEN 1 AND 10485760),

    max_concurrent_requests INTEGER NOT NULL
        CHECK (max_concurrent_requests > 0),

    timestamp_tolerance_seconds INTEGER NOT NULL
        CHECK (timestamp_tolerance_seconds BETWEEN 1 AND 3600),

    abuse_threshold INTEGER NOT NULL
        CHECK (abuse_threshold > 0),

    block_duration_seconds INTEGER NOT NULL
        CHECK (block_duration_seconds > 0),

    require_signature BOOLEAN NOT NULL DEFAULT TRUE,

    require_idempotency BOOLEAN NOT NULL DEFAULT TRUE,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (
        environment IN ('DEVELOPMENT', 'STAGING', 'PRODUCTION')
    )
);

CREATE INDEX idx_enabled_security_policies
ON security_policies(environment, policy_name)
WHERE enabled = TRUE;

-- ============================================================
-- 6. API ENDPOINTS
-- ============================================================

CREATE TABLE api_endpoints (
    endpoint_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    endpoint_code VARCHAR(120) NOT NULL UNIQUE,

    http_method VARCHAR(10) NOT NULL,

    route_pattern VARCHAR(300) NOT NULL,

    required_scope_id BIGINT
        REFERENCES api_scopes(scope_id),

    policy_id BIGINT NOT NULL
        REFERENCES security_policies(policy_id),

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    CHECK (
        http_method IN (
            'GET', 'POST', 'PUT', 'PATCH', 'DELETE'
        )
    ),

    UNIQUE (http_method, route_pattern)
);

CREATE INDEX idx_api_endpoints_policy
ON api_endpoints(policy_id, enabled);

-- ============================================================
-- 7. REQUEST RECORDS
-- ============================================================

CREATE TABLE api_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_uuid UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    client_id BIGINT
        REFERENCES api_clients(client_id),

    credential_id BIGINT
        REFERENCES api_credentials(credential_id),

    endpoint_id BIGINT
        REFERENCES api_endpoints(endpoint_id),

    client_ip INET NOT NULL,

    http_method VARCHAR(10) NOT NULL,

    request_path VARCHAR(1000) NOT NULL,

    request_timestamp TIMESTAMPTZ NOT NULL,

    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    body_sha256 CHAR(64),

    request_status request_status NOT NULL DEFAULT 'RECEIVED',

    response_status INTEGER,

    processing_duration_ms INTEGER,

    rejection_reason VARCHAR(500),

    CHECK (
        http_method IN (
            'GET', 'POST', 'PUT', 'PATCH', 'DELETE'
        )
    ),

    CHECK (
        response_status IS NULL
        OR response_status BETWEEN 100 AND 599
    ),

    CHECK (
        processing_duration_ms IS NULL
        OR processing_duration_ms >= 0
    ),

    CHECK (
        body_sha256 IS NULL
        OR body_sha256 ~ '^[a-f0-9]{64}$'
    )
);

CREATE INDEX idx_requests_client_time
ON api_requests(client_id, received_at DESC);

CREATE INDEX idx_requests_ip_time
ON api_requests(client_ip, received_at DESC);

CREATE INDEX idx_requests_status_time
ON api_requests(request_status, received_at DESC);

CREATE INDEX idx_requests_endpoint_time
ON api_requests(endpoint_id, received_at DESC);

CREATE INDEX idx_requests_rejections
ON api_requests(received_at DESC)
WHERE request_status IN (
    'REJECTED',
    'RATE_LIMITED',
    'BLOCKED'
);

-- ============================================================
-- 8. RATE LIMIT COUNTERS
-- ============================================================

CREATE TABLE rate_limit_counters (
    counter_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    identity_type VARCHAR(20) NOT NULL
        CHECK (identity_type IN ('CLIENT', 'IP', 'ENDPOINT')),

    identity_value VARCHAR(128) NOT NULL,

    policy_id BIGINT NOT NULL
        REFERENCES security_policies(policy_id),

    window_started_at TIMESTAMPTZ NOT NULL,

    request_count INTEGER NOT NULL DEFAULT 0
        CHECK (request_count >= 0),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    UNIQUE (
        identity_type,
        identity_value,
        policy_id,
        window_started_at
    )
);

CREATE INDEX idx_rate_counter_lookup
ON rate_limit_counters(
    identity_type,
    identity_value,
    policy_id,
    window_started_at DESC
);

-- ============================================================
-- 9. REPLAY PROTECTION
-- ============================================================

CREATE TABLE request_nonces (
    nonce_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id),

    nonce_hash CHAR(64) NOT NULL,

    request_id BIGINT
        REFERENCES api_requests(request_id),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    UNIQUE (client_id, nonce_hash),

    CHECK (nonce_hash ~ '^[a-f0-9]{64}$'),

    CHECK (expires_at > created_at)
);

CREATE INDEX idx_nonce_expiration
ON request_nonces(expires_at);

-- ============================================================
-- 10. IDEMPOTENCY
-- ============================================================

CREATE TABLE idempotency_records (
    idempotency_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id BIGINT NOT NULL
        REFERENCES api_clients(client_id),

    idempotency_key_hash CHAR(64) NOT NULL,

    request_fingerprint CHAR(64) NOT NULL,

    request_id BIGINT
        REFERENCES api_requests(request_id),

    response_status INTEGER,

    response_reference VARCHAR(150),

    completed BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    UNIQUE (client_id, idempotency_key_hash),

    CHECK (idempotency_key_hash ~ '^[a-f0-9]{64}$'),

    CHECK (request_fingerprint ~ '^[a-f0-9]{64}$'),

    CHECK (expires_at > created_at),

    CHECK (
        response_status IS NULL
        OR response_status BETWEEN 100 AND 599
    )
);

CREATE INDEX idx_idempotency_expiration
ON idempotency_records(expires_at);

-- ============================================================
-- 11. IP ACCESS CONTROL
-- ============================================================

CREATE TABLE ip_access_rules (
    rule_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    network CIDR NOT NULL,

    rule_type VARCHAR(20) NOT NULL
        CHECK (rule_type IN ('ALLOW', 'DENY')),

    reason VARCHAR(300) NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    expires_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_ip_access_network
ON ip_access_rules USING GIST(network inet_ops)
WHERE enabled = TRUE;

-- ============================================================
-- 12. ABUSE INCIDENTS
-- ============================================================

CREATE TABLE abuse_incidents (
    incident_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id BIGINT
        REFERENCES api_clients(client_id),

    source_ip INET NOT NULL,

    severity abuse_severity NOT NULL,

    incident_type VARCHAR(100) NOT NULL,

    failure_count INTEGER NOT NULL
        CHECK (failure_count > 0),

    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    blocked_until TIMESTAMPTZ,

    resolved_at TIMESTAMPTZ,

    resolution_note TEXT,

    CHECK (
        resolved_at IS NULL
        OR resolved_at >= detected_at
    )
);

CREATE INDEX idx_active_abuse_incidents
ON abuse_incidents(detected_at DESC)
WHERE resolved_at IS NULL;

CREATE INDEX idx_abuse_client
ON abuse_incidents(client_id, detected_at DESC);

-- ============================================================
-- 13. SECURITY AUDIT LOG
-- ============================================================

CREATE TABLE security_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id BIGINT
        REFERENCES api_requests(request_id),

    client_id BIGINT
        REFERENCES api_clients(client_id),

    event_type security_event_type NOT NULL,

    source_ip INET,

    description VARCHAR(1000) NOT NULL,

    event_metadata JSONB NOT NULL DEFAULT '{}'::JSONB,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CHECK (jsonb_typeof(event_metadata) = 'object')
);

CREATE INDEX idx_security_audit_client
ON security_audit(client_id, created_at DESC);

CREATE INDEX idx_security_audit_event
ON security_audit(event_type, created_at DESC);

CREATE INDEX idx_security_audit_metadata
ON security_audit USING GIN(event_metadata);

-- ============================================================
-- 14. REQUEST VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_api_request(
    p_body JSONB,
    p_max_bytes INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_name TEXT;
    v_email TEXT;
    v_amount NUMERIC;
BEGIN
    IF p_body IS NULL
       OR jsonb_typeof(p_body) <> 'object' THEN
        RETURN FALSE;
    END IF;

    IF octet_length(p_body::TEXT) > p_max_bytes THEN
        RETURN FALSE;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_body) AS key_name
        WHERE key_name NOT IN (
            'name',
            'email',
            'amount',
            'metadata'
        )
    ) THEN
        RETURN FALSE;
    END IF;

    v_name := p_body->>'name';
    v_email := p_body->>'email';

    IF v_name IS NULL
       OR LENGTH(TRIM(v_name)) = 0
       OR LENGTH(v_name) > 256 THEN
        RETURN FALSE;
    END IF;

    IF v_email IS NULL
       OR LENGTH(v_email) > 254
       OR v_email !~*
       '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,63}$' THEN
        RETURN FALSE;
    END IF;

    IF jsonb_typeof(p_body->'amount') <> 'number' THEN
        RETURN FALSE;
    END IF;

    BEGIN
        v_amount := (p_body->>'amount')::NUMERIC;
    EXCEPTION
        WHEN OTHERS THEN
            RETURN FALSE;
    END;

    IF v_amount <= 0 OR v_amount > 1000000 THEN
        RETURN FALSE;
    END IF;

    IF p_body ? 'metadata' THEN
        IF jsonb_typeof(p_body->'metadata') <> 'object' THEN
            RETURN FALSE;
        END IF;

        IF jsonb_object_length(p_body->'metadata') > 10 THEN
            RETURN FALSE;
        END IF;
    END IF;

    RETURN TRUE;
END;
$$;

-- ============================================================
-- 15. CREDENTIAL VALIDATION
-- ============================================================

CREATE OR REPLACE FUNCTION credential_is_valid(
    p_credential_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM api_credentials c
        JOIN api_clients cl
          ON cl.client_id = c.client_id
        WHERE c.credential_id = p_credential_id
          AND c.status = 'ACTIVE'
          AND cl.active = TRUE
          AND (
              c.expires_at IS NULL
              OR c.expires_at > NOW()
          )
    );
$$;

-- ============================================================
-- 16. AUTHORIZATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION client_has_scope(
    p_client_id BIGINT,
    p_scope_code VARCHAR
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM client_scopes cs
        JOIN api_scopes s
          ON s.scope_id = cs.scope_id
        JOIN api_clients c
          ON c.client_id = cs.client_id
        WHERE cs.client_id = p_client_id
          AND s.scope_code = p_scope_code
          AND c.active = TRUE
    );
$$;

-- ============================================================
-- 17. IP POLICY EVALUATION
-- ============================================================

CREATE OR REPLACE FUNCTION ip_is_denied(
    p_ip INET
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM ip_access_rules r
        WHERE r.enabled = TRUE
          AND r.rule_type = 'DENY'
          AND p_ip <<= r.network
          AND (
              r.expires_at IS NULL
              OR r.expires_at > NOW()
          )
    );
$$;

-- ============================================================
-- 18. ATOMIC RATE-LIMIT PROCESSING
-- ============================================================

CREATE OR REPLACE FUNCTION consume_rate_limit(
    p_identity_type VARCHAR,
    p_identity_value VARCHAR,
    p_policy_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_policy security_policies%ROWTYPE;
    v_window TIMESTAMPTZ;
    v_count INTEGER;
BEGIN
    SELECT *
    INTO v_policy
    FROM security_policies
    WHERE policy_id = p_policy_id
      AND enabled = TRUE
    FOR SHARE;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    v_window := to_timestamp(
        FLOOR(
            EXTRACT(EPOCH FROM NOW()) /
            v_policy.window_seconds
        ) * v_policy.window_seconds
    );

    INSERT INTO rate_limit_counters (
        identity_type,
        identity_value,
        policy_id,
        window_started_at,
        request_count
    )
    VALUES (
        p_identity_type,
        p_identity_value,
        p_policy_id,
        v_window,
        1
    )
    ON CONFLICT (
        identity_type,
        identity_value,
        policy_id,
        window_started_at
    )
    DO UPDATE
    SET request_count =
        rate_limit_counters.request_count + 1,
        updated_at = NOW()
    RETURNING request_count INTO v_count;

    RETURN v_count <= v_policy.requests_per_window;
END;
$$;

-- ============================================================
-- 19. ATOMIC REPLAY-PROTECTION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION register_request_nonce(
    p_client_id BIGINT,
    p_nonce_hash CHAR(64),
    p_request_id BIGINT,
    p_ttl_seconds INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_ttl_seconds < 1 OR p_ttl_seconds > 3600 THEN
        RAISE EXCEPTION 'Invalid nonce expiration';
    END IF;

    INSERT INTO request_nonces (
        client_id,
        nonce_hash,
        request_id,
        expires_at
    )
    VALUES (
        p_client_id,
        p_nonce_hash,
        p_request_id,
        NOW() + make_interval(secs => p_ttl_seconds)
    )
    ON CONFLICT (client_id, nonce_hash)
    DO NOTHING;

    RETURN FOUND;
END;
$$;

-- ============================================================
-- 20. REQUEST STATUS TRANSITION TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION enforce_request_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.request_status = NEW.request_status THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.request_status = 'RECEIVED'
            AND NEW.request_status IN (
                'AUTHENTICATED',
                'REJECTED',
                'RATE_LIMITED',
                'BLOCKED'
            ))
        OR
        (OLD.request_status = 'AUTHENTICATED'
            AND NEW.request_status IN (
                'AUTHORIZED',
                'REJECTED'
            ))
        OR
        (OLD.request_status = 'AUTHORIZED'
            AND NEW.request_status IN (
                'ACCEPTED',
                'REJECTED'
            ))
        OR
        (OLD.request_status = 'ACCEPTED'
            AND NEW.request_status IN (
                'COMPLETED',
                'REJECTED'
            ))
    ) THEN
        RAISE EXCEPTION
            'Invalid request transition: % -> %',
            OLD.request_status,
            NEW.request_status;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_request_transition
BEFORE UPDATE OF request_status
ON api_requests
FOR EACH ROW
EXECUTE FUNCTION enforce_request_transition();

-- ============================================================
-- 21. AUDIT INSERTION TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION audit_request_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.request_status IS DISTINCT FROM NEW.request_status THEN
        INSERT INTO security_audit (
            request_id,
            client_id,
            event_type,
            source_ip,
            description,
            event_metadata
        )
        VALUES (
            NEW.request_id,
            NEW.client_id,
            CASE
                WHEN NEW.request_status = 'RATE_LIMITED'
                    THEN 'RATE_LIMIT'::security_event_type
                WHEN NEW.request_status = 'BLOCKED'
                    THEN 'ABUSE_DETECTED'::security_event_type
                WHEN NEW.request_status = 'COMPLETED'
                    THEN 'REQUEST_ACCEPTED'::security_event_type
                WHEN NEW.request_status = 'REJECTED'
                    THEN 'REQUEST_REJECTED'::security_event_type
                ELSE 'REQUEST_ACCEPTED'::security_event_type
            END,
            NEW.client_ip,
            COALESCE(
                NEW.rejection_reason,
                'Request state changed'
            ),
            jsonb_build_object(
                'previous_status', OLD.request_status,
                'new_status', NEW.request_status
            )
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_request_audit
AFTER UPDATE OF request_status
ON api_requests
FOR EACH ROW
EXECUTE FUNCTION audit_request_status();

-- ============================================================
-- 22. IDEMPOTENCY REGISTRATION
-- ============================================================

CREATE OR REPLACE FUNCTION register_idempotency(
    p_client_id BIGINT,
    p_key_hash CHAR(64),
    p_fingerprint CHAR(64),
    p_request_id BIGINT,
    p_ttl_seconds INTEGER
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_existing idempotency_records%ROWTYPE;
BEGIN
    IF p_ttl_seconds < 1 OR p_ttl_seconds > 86400 THEN
        RAISE EXCEPTION 'Invalid idempotency expiration';
    END IF;

    INSERT INTO idempotency_records (
        client_id,
        idempotency_key_hash,
        request_fingerprint,
        request_id,
        expires_at
    )
    VALUES (
        p_client_id,
        p_key_hash,
        p_fingerprint,
        p_request_id,
        NOW() + make_interval(secs => p_ttl_seconds)
    )
    ON CONFLICT (client_id, idempotency_key_hash)
    DO NOTHING;

    IF FOUND THEN
        RETURN TRUE;
    END IF;

    SELECT *
    INTO v_existing
    FROM idempotency_records
    WHERE client_id = p_client_id
      AND idempotency_key_hash = p_key_hash
    FOR UPDATE;

    IF v_existing.expires_at <= NOW() THEN
        UPDATE idempotency_records
        SET request_fingerprint = p_fingerprint,
            request_id = p_request_id,
            response_status = NULL,
            response_reference = NULL,
            completed = FALSE,
            created_at = NOW(),
            expires_at = NOW() + make_interval(secs => p_ttl_seconds)
        WHERE idempotency_id = v_existing.idempotency_id;

        RETURN TRUE;
    END IF;

    IF v_existing.request_fingerprint <> p_fingerprint THEN
        RAISE EXCEPTION
            'Idempotency key reused with a different payload';
    END IF;

    RETURN FALSE;
END;
$$;

-- ============================================================
-- 23. SECRET ROTATION PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE rotate_api_credential(
    p_credential_id BIGINT,
    p_new_fingerprint VARCHAR,
    p_key_prefix VARCHAR
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_client_id BIGINT;
    v_version INTEGER;
BEGIN
    IF LENGTH(p_new_fingerprint) < 32 THEN
        RAISE EXCEPTION 'Invalid new secret fingerprint';
    END IF;

    IF p_key_prefix !~ '^[A-Za-z0-9_-]{4,16}$' THEN
        RAISE EXCEPTION 'Invalid key prefix';
    END IF;

    SELECT client_id, secret_version
    INTO v_client_id, v_version
    FROM api_credentials
    WHERE credential_id = p_credential_id
      AND status = 'ACTIVE'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active credential not found';
    END IF;

    UPDATE api_credentials
    SET status = 'REVOKED',
        revoked_at = NOW()
    WHERE credential_id = p_credential_id;

    INSERT INTO api_credentials (
        client_id,
        key_prefix,
        secret_fingerprint,
        secret_version,
        status
    )
    VALUES (
        v_client_id,
        p_key_prefix,
        p_new_fingerprint,
        v_version + 1,
        'ACTIVE'
    );

    INSERT INTO security_audit (
        client_id,
        event_type,
        description,
        event_metadata
    )
    VALUES (
        v_client_id,
        'SECRET_ROTATED',
        'API credential rotated',
        jsonb_build_object(
            'previous_version', v_version,
            'new_version', v_version + 1
        )
    );
END;
$$;

-- ============================================================
-- 24. CREDENTIAL REVOCATION PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE revoke_api_credential(
    p_credential_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_client_id BIGINT;
BEGIN
    UPDATE api_credentials
    SET status = 'REVOKED',
        revoked_at = NOW()
    WHERE credential_id = p_credential_id
      AND status <> 'REVOKED'
    RETURNING client_id INTO v_client_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Credential not found or already revoked';
    END IF;

    INSERT INTO security_audit (
        client_id,
        event_type,
        description
    )
    VALUES (
        v_client_id,
        'SECRET_REVOKED',
        'Credential revoked by administrative action'
    );
END;
$$;

-- ============================================================
-- 25. SECURITY EVALUATION VIEW
-- ============================================================

CREATE OR REPLACE VIEW api_security_overview AS
SELECT
    c.client_id,
    c.client_code,
    c.client_name,
    c.environment,
    c.active AS client_active,

    COUNT(DISTINCT cr.credential_id)
        FILTER (WHERE cr.status = 'ACTIVE')
        AS active_credentials,

    COUNT(DISTINCT r.request_id)
        AS total_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (
            WHERE r.request_status = 'REJECTED'
        ) AS rejected_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (
            WHERE r.request_status = 'RATE_LIMITED'
        ) AS rate_limited_requests,

    COUNT(DISTINCT r.request_id)
        FILTER (
            WHERE r.request_status = 'COMPLETED'
        ) AS completed_requests

FROM api_clients c

LEFT JOIN api_credentials cr
    ON cr.client_id = c.client_id

LEFT JOIN api_requests r
    ON r.client_id = c.client_id

GROUP BY
    c.client_id,
    c.client_code,
    c.client_name,
    c.environment,
    c.active;

-- ============================================================
-- 26. SECURITY INCIDENT REPORT
-- ============================================================

CREATE OR REPLACE VIEW security_incident_report AS
SELECT
    i.incident_id,
    c.client_code,
    i.source_ip,
    i.severity,
    i.incident_type,
    i.failure_count,
    i.detected_at,
    i.blocked_until,
    i.resolved_at,
    CASE
        WHEN i.resolved_at IS NOT NULL THEN 'RESOLVED'
        WHEN i.blocked_until > NOW() THEN 'BLOCKED'
        ELSE 'UNDER_REVIEW'
    END AS incident_state
FROM abuse_incidents i
LEFT JOIN api_clients c
    ON c.client_id = i.client_id;

-- ============================================================
-- 27. RATE-LIMIT REPORT USING CTE
-- ============================================================

CREATE OR REPLACE FUNCTION get_rate_limit_report(
    p_from TIMESTAMPTZ,
    p_to TIMESTAMPTZ
)
RETURNS TABLE (
    identity_type VARCHAR,
    identity_value VARCHAR,
    total_requests BIGINT,
    policy_id BIGINT
)
LANGUAGE SQL
STABLE
AS $$
    WITH aggregated AS (
        SELECT
            r.identity_type,
            r.identity_value,
            SUM(r.request_count)::BIGINT AS total_requests,
            r.policy_id
        FROM rate_limit_counters r
        WHERE r.window_started_at >= p_from
          AND r.window_started_at < p_to
        GROUP BY
            r.identity_type,
            r.identity_value,
            r.policy_id
    )
    SELECT
        a.identity_type,
        a.identity_value,
        a.total_requests,
        a.policy_id
    FROM aggregated a
    ORDER BY a.total_requests DESC;
$$;

-- ============================================================
-- 28. SAMPLE DATA
-- ============================================================

INSERT INTO api_clients (
    client_code,
    client_name,
    environment
)
VALUES
    (
        'enterprise-payments',
        'Enterprise Payment Platform',
        'PRODUCTION'
    ),
    (
        'analytics-service',
        'Enterprise Analytics Service',
        'STAGING'
    ),
    (
        'mobile-application',
        'Customer Mobile Application',
        'PRODUCTION'
    );

INSERT INTO api_scopes (
    scope_code,
    description
)
VALUES
    ('payments:create', 'Create payment transactions'),
    ('payments:read', 'Read payment transactions'),
    ('analytics:read', 'Read analytical API data'),
    ('admin:security', 'Manage API security policies');

INSERT INTO client_scopes (
    client_id,
    scope_id,
    granted_by
)
SELECT
    c.client_id,
    s.scope_id,
    'security-admin'
FROM api_clients c
JOIN api_scopes s
    ON (
        c.client_code = 'enterprise-payments'
        AND s.scope_code IN (
            'payments:create',
            'payments:read'
        )
    )
    OR (
        c.client_code = 'analytics-service'
        AND s.scope_code = 'analytics:read'
    )
    OR (
        c.client_code = 'mobile-application'
        AND s.scope_code IN (
            'payments:create',
            'payments:read'
        )
    );

INSERT INTO security_policies (
    policy_name,
    environment,
    rate_algorithm,
    requests_per_window,
    window_seconds,
    burst_limit,
    max_body_bytes,
    max_concurrent_requests,
    timestamp_tolerance_seconds,
    abuse_threshold,
    block_duration_seconds,
    require_signature,
    require_idempotency
)
VALUES
    (
        'production-payment-policy',
        'PRODUCTION',
        'SLIDING_WINDOW',
        100,
        60,
        20,
        16384,
        200,
        300,
        5,
        300,
        TRUE,
        TRUE
    ),
    (
        'staging-analytics-policy',
        'STAGING',
        'FIXED_WINDOW',
        500,
        60,
        50,
        32768,
        100,
        300,
        10,
        120,
        TRUE,
        FALSE
    );

INSERT INTO api_endpoints (
    endpoint_code,
    http_method,
    route_pattern,
    required_scope_id,
    policy_id
)
SELECT
    'CREATE_PAYMENT',
    'POST',
    '/api/v1/payments',
    s.scope_id,
    p.policy_id
FROM api_scopes s
CROSS JOIN security_policies p
WHERE s.scope_code = 'payments:create'
  AND p.policy_name = 'production-payment-policy';

INSERT INTO api_endpoints (
    endpoint_code,
    http_method,
    route_pattern,
    required_scope_id,
    policy_id
)
SELECT
    'READ_ANALYTICS',
    'GET',
    '/api/v1/analytics',
    s.scope_id,
    p.policy_id
FROM api_scopes s
CROSS JOIN security_policies p
WHERE s.scope_code = 'analytics:read'
  AND p.policy_name = 'staging-analytics-policy';

INSERT INTO api_credentials (
    client_id,
    key_prefix,
    secret_fingerprint,
    secret_version,
    status
)
SELECT
    client_id,
    CASE client_code
        WHEN 'enterprise-payments' THEN 'pay_prod'
        WHEN 'analytics-service' THEN 'ana_stage'
        ELSE 'mob_prod'
    END,
    repeat('a', 64),
    1,
    'ACTIVE'
FROM api_clients;

INSERT INTO api_requests (
    client_id,
    credential_id,
    endpoint_id,
    client_ip,
    http_method,
    request_path,
    request_timestamp,
    body_sha256,
    request_status,
    response_status,
    rejection_reason
)
SELECT
    c.client_id,
    cr.credential_id,
    e.endpoint_id,
    '192.0.2.10'::INET,
    'POST',
    '/api/v1/payments',
    NOW(),
    repeat('b', 64),
    'COMPLETED',
    200,
    NULL
FROM api_clients c
JOIN api_credentials cr
    ON cr.client_id = c.client_id
JOIN api_endpoints e
    ON e.endpoint_code = 'CREATE_PAYMENT'
WHERE c.client_code = 'enterprise-payments';

INSERT INTO api_requests (
    client_id,
    credential_id,
    endpoint_id,
    client_ip,
    http_method,
    request_path,
    request_timestamp,
    request_status,
    response_status,
    rejection_reason
)
SELECT
    c.client_id,
    cr.credential_id,
    e.endpoint_id,
    '192.0.2.20'::INET,
    'POST',
    '/api/v1/payments',
    NOW(),
    'RATE_LIMITED',
    429,
    'Request quota exceeded'
FROM api_clients c
JOIN api_credentials cr
    ON cr.client_id = c.client_id
JOIN api_endpoints e
    ON e.endpoint_code = 'CREATE_PAYMENT'
WHERE c.client_code = 'enterprise-payments';

INSERT INTO abuse_incidents (
    client_id,
    source_ip,
    severity,
    incident_type,
    failure_count,
    blocked_until
)
SELECT
    client_id,
    '198.51.100.25'::INET,
    'HIGH',
    'Repeated authentication failures',
    8,
    NOW() + INTERVAL '5 minutes'
FROM api_clients
WHERE client_code = 'mobile-application';

INSERT INTO ip_access_rules (
    network,
    rule_type,
    reason
)
VALUES
    (
        '198.51.100.25/32',
        'DENY',
        'Repeated malicious authentication attempts'
    );

INSERT INTO security_audit (
    client_id,
    event_type,
    source_ip,
    description,
    event_metadata
)
SELECT
    client_id,
    'ABUSE_DETECTED',
    '198.51.100.25'::INET,
    'Automated abuse detection triggered',
    jsonb_build_object(
        'failure_count', 8,
        'detection_method', 'authentication_threshold'
    )
FROM api_clients
WHERE client_code = 'mobile-application';

COMMIT;

-- ============================================================
-- 29. EXECUTION EXAMPLES
-- ============================================================

-- Retrieve registered API clients.
SELECT
    client_code,
    client_name,
    environment,
    active
FROM api_clients
ORDER BY client_id;

-- Verify credential eligibility.
SELECT
    credential_id,
    credential_is_valid(credential_id) AS eligible
FROM api_credentials;

-- Verify scope-based authorization.
SELECT
    client_code,
    client_has_scope(client_id, 'payments:create') AS can_create_payment
FROM api_clients;

-- Validate a request payload.
SELECT validate_api_request(
    '{
        "name": "Enterprise Customer",
        "email": "customer@example.com",
        "amount": 2500,
        "metadata": {
            "channel": "web"
        }
    }'::JSONB,
    16384
) AS payload_valid;

-- Reject an unexpected field.
SELECT validate_api_request(
    '{
        "name": "Customer",
        "email": "customer@example.com",
        "amount": 2500,
        "is_admin": true
    }'::JSONB,
    16384
) AS invalid_payload;

-- Evaluate IP access.
SELECT ip_is_denied('198.51.100.25'::INET);

-- Display API security overview.
SELECT *
FROM api_security_overview
ORDER BY total_requests DESC;

-- Display active security incidents.
SELECT *
FROM security_incident_report
WHERE incident_state <> 'RESOLVED'
ORDER BY detected_at DESC;

-- Aggregate API requests by status.
SELECT
    request_status,
    COUNT(*) AS request_count,
    AVG(processing_duration_ms) AS avg_duration_ms
FROM api_requests
GROUP BY request_status
ORDER BY request_count DESC;

-- Retrieve security events.
SELECT
    event_type,
    COUNT(*) AS event_count
FROM security_audit
WHERE created_at >= NOW() - INTERVAL '24 hours'
GROUP BY event_type
ORDER BY event_count DESC;

-- Process an atomic rate-limit request.
SELECT consume_rate_limit(
    'CLIENT',
    'enterprise-payments',
    (
        SELECT policy_id
        FROM security_policies
        WHERE policy_name = 'production-payment-policy'
    )
);

-- Demonstrate nonce registration.
-- A repeated nonce for the same client returns FALSE.
SELECT register_request_nonce(
    (
        SELECT client_id
        FROM api_clients
        WHERE client_code = 'enterprise-payments'
    ),
    repeat('c', 64),
    NULL,
    300
);

-- Idempotency registration.
SELECT register_idempotency(
    (
        SELECT client_id
        FROM api_clients
        WHERE client_code = 'enterprise-payments'
    ),
    repeat('d', 64),
    repeat('e', 64),
    NULL,
    3600
);

-- ============================================================
-- 30. TRANSACTIONAL SECRET ROTATION
-- ============================================================

-- The replacement fingerprint is illustrative, not a real
-- secret or cryptographic key. Production applications must
-- generate secrets through a secure secrets-management system.

BEGIN;

CALL rotate_api_credential(
    (
        SELECT credential_id
        FROM api_credentials c
        JOIN api_clients cl
            ON cl.client_id = c.client_id
        WHERE cl.client_code = 'enterprise-payments'
          AND c.status = 'ACTIVE'
        LIMIT 1
    ),
    repeat('f', 64),
    'pay_new'
);

COMMIT;

-- ============================================================
-- 31. DATA RETENTION
-- ============================================================

-- Execute as a scheduled maintenance transaction.
-- Retain security evidence according to organizational policy.

BEGIN;

DELETE FROM request_nonces
WHERE expires_at < NOW() - INTERVAL '1 day';

DELETE FROM idempotency_records
WHERE expires_at < NOW() - INTERVAL '1 day';

DELETE FROM rate_limit_counters
WHERE window_started_at < NOW() - INTERVAL '7 days';

COMMIT;

-- ============================================================
-- 32. PRODUCTION SECURITY PRIVILEGES
-- ============================================================

-- Run the following commands using a database administrator.
-- The application role must not own the schema or tables.
--
-- CREATE ROLE api_security_app LOGIN;
-- GRANT USAGE ON SCHEMA api_security TO api_security_app;
-- GRANT SELECT, INSERT ON api_security.api_requests
-- TO api_security_app;
-- GRANT SELECT ON api_security.api_endpoints,
-- api_security.security_policies,
-- api_security.api_scopes,
-- api_security.client_scopes
-- TO api_security_app;
-- GRANT EXECUTE ON FUNCTION
-- api_security.consume_rate_limit(VARCHAR, VARCHAR, BIGINT)
-- TO api_security_app;
-- GRANT EXECUTE ON FUNCTION
-- api_security.register_request_nonce(BIGINT, CHAR, BIGINT, INTEGER)
-- TO api_security_app;
-- REVOKE ALL ON api_security.api_credentials
-- FROM PUBLIC;
-- REVOKE ALL ON api_security.security_audit
-- FROM PUBLIC;
--
-- Use separate administrative roles for credential rotation,
-- incident resolution, policy changes and audit access.
--
-- Database functions do not replace authentication at the
-- API gateway. Signature verification, distributed rate
-- limiting and secret custody belong to trusted application
-- infrastructure.
