-- ============================================================
-- WEB SECURITY MANAGEMENT DATABASE
-- PostgreSQL 15+
--
-- Domains:
-- XSS, CSRF, SQL injection, CORS, clickjacking,
-- security headers, sessions, request auditing,
-- and security policy evaluation.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS web_security;

SET search_path TO web_security, public;

-- ============================================================
-- ENUMERATED DOMAIN TYPES
-- ============================================================

CREATE TYPE threat_type AS ENUM (
    'XSS',
    'CSRF',
    'SQL_INJECTION',
    'CORS',
    'CLICKJACKING',
    'SECURITY_HEADERS'
);

CREATE TYPE decision_type AS ENUM (
    'ALLOW',
    'BLOCK',
    'VALIDATION_REQUIRED'
);

CREATE TYPE session_status AS ENUM (
    'ACTIVE',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE request_method AS ENUM (
    'GET',
    'HEAD',
    'OPTIONS',
    'POST',
    'PUT',
    'PATCH',
    'DELETE'
);

-- ============================================================
-- USERS
-- ============================================================

CREATE TABLE security_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    username VARCHAR(100) NOT NULL UNIQUE,

    email VARCHAR(254) NOT NULL UNIQUE,

    password_hash TEXT NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT username_format CHECK (
        username ~ '^[A-Za-z0-9_.-]{3,100}$'
    ),

    CONSTRAINT password_hash_not_empty CHECK (
        LENGTH(password_hash) >= 20
    )
);

-- ============================================================
-- APPLICATIONS
-- ============================================================

CREATE TABLE applications (
    application_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_name VARCHAR(150) NOT NULL UNIQUE,

    base_url TEXT NOT NULL,

    environment VARCHAR(20) NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT environment_valid CHECK (
        environment IN ('DEVELOPMENT', 'STAGING', 'PRODUCTION')
    ),

    CONSTRAINT application_https CHECK (
        base_url ~ '^https://[^/]+/?$'
    )
);

-- ============================================================
-- ALLOWED CORS ORIGINS
-- ============================================================

CREATE TABLE cors_origins (
    origin_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    origin TEXT NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT cors_origin_https CHECK (
        origin ~ '^https://[^/]+$'
    ),

    CONSTRAINT unique_application_origin
        UNIQUE (application_id, origin)
);

CREATE INDEX idx_cors_enabled_origins
ON cors_origins(application_id, origin)
WHERE enabled = TRUE;

-- ============================================================
-- SECURITY POLICY CONFIGURATION
-- ============================================================

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id)
        ON DELETE CASCADE,

    policy_version INTEGER NOT NULL DEFAULT 1,

    xss_protection BOOLEAN NOT NULL DEFAULT TRUE,

    csrf_protection BOOLEAN NOT NULL DEFAULT TRUE,

    sql_parameterization_required BOOLEAN NOT NULL DEFAULT TRUE,

    cors_restriction BOOLEAN NOT NULL DEFAULT TRUE,

    clickjacking_protection BOOLEAN NOT NULL DEFAULT TRUE,

    security_headers_required BOOLEAN NOT NULL DEFAULT TRUE,

    force_https BOOLEAN NOT NULL DEFAULT TRUE,

    max_request_bytes INTEGER NOT NULL DEFAULT 16384,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT policy_version_positive CHECK (
        policy_version > 0
    ),

    CONSTRAINT request_size_valid CHECK (
        max_request_bytes BETWEEN 1024 AND 10485760
    ),

    CONSTRAINT unique_application_policy_version
        UNIQUE (application_id, policy_version)
);

CREATE INDEX idx_security_policy_application
ON security_policies(application_id, created_at DESC);

-- ============================================================
-- HTTP SECURITY HEADERS
-- ============================================================

CREATE TABLE security_header_policies (
    header_policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_id BIGINT NOT NULL
        REFERENCES security_policies(policy_id)
        ON DELETE CASCADE,

    header_name VARCHAR(100) NOT NULL,

    header_value TEXT NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    CONSTRAINT unique_policy_header
        UNIQUE (policy_id, header_name),

    CONSTRAINT header_name_valid CHECK (
        header_name ~ '^[A-Za-z0-9-]+$'
    ),

    CONSTRAINT header_value_valid CHECK (
        LENGTH(header_value) BETWEEN 1 AND 4096
        AND POSITION(CHR(10) IN header_value) = 0
        AND POSITION(CHR(13) IN header_value) = 0
    )
);

-- ============================================================
-- USER SESSIONS
-- ============================================================

CREATE TABLE user_sessions (
    session_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id BIGINT NOT NULL
        REFERENCES security_users(user_id)
        ON DELETE CASCADE,

    csrf_token_hash BYTEA NOT NULL,

    status session_status NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    expires_at TIMESTAMPTZ NOT NULL,

    revoked_at TIMESTAMPTZ,

    CONSTRAINT valid_session_expiry CHECK (
        expires_at > created_at
    ),

    CONSTRAINT valid_revocation CHECK (
        (status = 'REVOKED' AND revoked_at IS NOT NULL)
        OR
        (status <> 'REVOKED' AND revoked_at IS NULL)
    ),

    CONSTRAINT csrf_hash_length CHECK (
        OCTET_LENGTH(csrf_token_hash) = 32
    )
);

CREATE INDEX idx_sessions_user_status
ON user_sessions(user_id, status);

CREATE INDEX idx_sessions_expiry
ON user_sessions(expires_at)
WHERE status = 'ACTIVE';

-- ============================================================
-- HTTP REQUEST LOG
-- ============================================================

CREATE TABLE security_requests (
    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id),

    session_id UUID
        REFERENCES user_sessions(session_id)
        ON DELETE SET NULL,

    http_method request_method NOT NULL,

    request_path TEXT NOT NULL,

    origin TEXT,

    content_type VARCHAR(150),

    client_ip INET,

    request_size INTEGER NOT NULL DEFAULT 0,

    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT request_path_valid CHECK (
        LEFT(request_path, 1) = '/'
        AND LENGTH(request_path) <= 4096
    ),

    CONSTRAINT request_size_nonnegative CHECK (
        request_size >= 0
    ),

    CONSTRAINT origin_length_valid CHECK (
        origin IS NULL OR LENGTH(origin) <= 2048
    )
);

CREATE INDEX idx_requests_application_time
ON security_requests(application_id, received_at DESC);

CREATE INDEX idx_requests_origin
ON security_requests(origin);

-- ============================================================
-- SECURITY EVALUATION RESULTS
-- ============================================================

CREATE TABLE security_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    request_id BIGINT
        REFERENCES security_requests(request_id)
        ON DELETE SET NULL,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id),

    threat threat_type NOT NULL,

    decision decision_type NOT NULL,

    description TEXT NOT NULL,

    blocked BOOLEAN GENERATED ALWAYS AS (
        decision = 'BLOCK'
    ) STORED,

    event_timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT event_description_length CHECK (
        LENGTH(description) BETWEEN 1 AND 2000
    )
);

CREATE INDEX idx_events_threat_time
ON security_events(threat, event_timestamp DESC);

CREATE INDEX idx_events_blocked_time
ON security_events(event_timestamp DESC)
WHERE decision = 'BLOCK';

CREATE INDEX idx_events_application_threat
ON security_events(application_id, threat);

-- ============================================================
-- SQL INJECTION AUDIT
-- ============================================================

CREATE TABLE sql_security_audits (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id),

    query_identifier VARCHAR(150) NOT NULL,

    parameterized BOOLEAN NOT NULL,

    rejected BOOLEAN NOT NULL DEFAULT FALSE,

    database_role VARCHAR(100) NOT NULL,

    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_sql_audit_failures
ON sql_security_audits(recorded_at DESC)
WHERE rejected = TRUE;

-- ============================================================
-- REVIEWABLE SECURITY FINDINGS
-- ============================================================

CREATE TABLE security_findings (
    finding_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    application_id BIGINT NOT NULL
        REFERENCES applications(application_id),

    threat threat_type NOT NULL,

    severity VARCHAR(20) NOT NULL,

    finding_description TEXT NOT NULL,

    remediation_status VARCHAR(20) NOT NULL DEFAULT 'OPEN',

    detected_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    resolved_at TIMESTAMPTZ,

    CONSTRAINT severity_valid CHECK (
        severity IN ('LOW', 'MEDIUM', 'HIGH', 'CRITICAL')
    ),

    CONSTRAINT remediation_valid CHECK (
        remediation_status IN (
            'OPEN',
            'INVESTIGATING',
            'REMEDIATED',
            'ACCEPTED'
        )
    ),

    CONSTRAINT resolution_timestamp_valid CHECK (
        (remediation_status IN ('REMEDIATED', 'ACCEPTED')
            AND resolved_at IS NOT NULL)
        OR
        (remediation_status NOT IN ('REMEDIATED', 'ACCEPTED')
            AND resolved_at IS NULL)
    )
);

CREATE INDEX idx_open_security_findings
ON security_findings(application_id, severity, detected_at DESC)
WHERE remediation_status = 'OPEN';

-- ============================================================
-- SESSION VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_session(
    p_session_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_valid BOOLEAN;
BEGIN
    SELECT EXISTS (
        SELECT 1
        FROM user_sessions
        WHERE session_id = p_session_id
          AND status = 'ACTIVE'
          AND expires_at > NOW()
    )
    INTO v_valid;

    RETURN v_valid;
END;
$$;

-- ============================================================
-- CORS ELIGIBILITY FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION is_origin_allowed(
    p_application_id BIGINT,
    p_origin TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_origin IS NULL OR LENGTH(p_origin) > 2048 THEN
        RETURN FALSE;
    END IF;

    IF p_origin !~ '^https://[^/]+$' THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
        FROM cors_origins
        WHERE application_id = p_application_id
          AND origin = p_origin
          AND enabled = TRUE
    );
END;
$$;

-- ============================================================
-- SECURITY EVENT AUDIT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION prevent_event_modification()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION
        'Security events are immutable and cannot be modified or deleted.';
END;
$$;

CREATE TRIGGER security_events_immutable
BEFORE UPDATE OR DELETE ON security_events
FOR EACH ROW
EXECUTE FUNCTION prevent_event_modification();

-- ============================================================
-- SECURITY FINDING TIMESTAMP TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION maintain_finding_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.remediation_status IN ('REMEDIATED', 'ACCEPTED') THEN
        IF OLD.remediation_status NOT IN ('REMEDIATED', 'ACCEPTED') THEN
            NEW.resolved_at := NOW();
        END IF;
    ELSE
        NEW.resolved_at := NULL;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER security_finding_timestamp
BEFORE UPDATE OF remediation_status ON security_findings
FOR EACH ROW
EXECUTE FUNCTION maintain_finding_timestamp();

-- ============================================================
-- REQUEST SECURITY EVALUATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION evaluate_request(
    p_request_id BIGINT
)
RETURNS decision_type
LANGUAGE plpgsql
AS $$
DECLARE
    v_request security_requests%ROWTYPE;
    v_policy security_policies%ROWTYPE;
    v_decision decision_type := 'ALLOW';
    v_reason TEXT := 'Request passed configured checks.';
BEGIN
    SELECT *
    INTO v_request
    FROM security_requests
    WHERE request_id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Request % does not exist.', p_request_id;
    END IF;

    SELECT *
    INTO v_policy
    FROM security_policies
    WHERE application_id = v_request.application_id
    ORDER BY policy_version DESC
    LIMIT 1;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No security policy configured.';
    END IF;

    IF v_request.request_size > v_policy.max_request_bytes THEN
        v_decision := 'BLOCK';
        v_reason := 'Request exceeds configured size limit.';

    ELSIF (
        v_policy.cors_restriction
        AND v_request.origin IS NOT NULL
        AND NOT is_origin_allowed(
            v_request.application_id,
            v_request.origin
        )
    ) THEN
        v_decision := 'BLOCK';
        v_reason := 'CORS origin rejected.';

    ELSIF (
        v_policy.csrf_protection
        AND v_request.http_method NOT IN ('GET', 'HEAD', 'OPTIONS')
        AND v_request.session_id IS NOT NULL
        AND NOT validate_session(v_request.session_id)
    ) THEN
        v_decision := 'BLOCK';
        v_reason := 'Session validation failed.';

    END IF;

    INSERT INTO security_events (
        request_id,
        application_id,
        threat,
        decision,
        description
    )
    VALUES (
        v_request.request_id,
        v_request.application_id,
        CASE
            WHEN v_reason LIKE 'CORS%' THEN 'CORS'::threat_type
            WHEN v_reason LIKE 'Session%' THEN 'CSRF'::threat_type
            ELSE 'SECURITY_HEADERS'::threat_type
        END,
        v_decision,
        v_reason
    );

    RETURN v_decision;
END;
$$;

-- ============================================================
-- SECURITY REPORTING VIEW
-- ============================================================

CREATE OR REPLACE VIEW security_event_summary AS
SELECT
    a.application_name,
    e.threat,
    e.decision,
    COUNT(*) AS event_count,
    MIN(e.event_timestamp) AS first_seen,
    MAX(e.event_timestamp) AS last_seen
FROM security_events e
JOIN applications a
    ON a.application_id = e.application_id
GROUP BY
    a.application_name,
    e.threat,
    e.decision;

-- ============================================================
-- APPLICATION SECURITY POSTURE VIEW
-- ============================================================

CREATE OR REPLACE VIEW application_security_posture AS
SELECT
    a.application_id,
    a.application_name,
    a.environment,
    COUNT(DISTINCT p.policy_id) AS policy_count,
    COUNT(DISTINCT c.origin_id) AS enabled_origins,
    COUNT(DISTINCT f.finding_id)
        FILTER (
            WHERE f.remediation_status = 'OPEN'
        ) AS open_findings,
    COUNT(DISTINCT f.finding_id)
        FILTER (
            WHERE f.severity = 'CRITICAL'
              AND f.remediation_status = 'OPEN'
        ) AS critical_findings
FROM applications a
LEFT JOIN security_policies p
    ON p.application_id = a.application_id
LEFT JOIN cors_origins c
    ON c.application_id = a.application_id
   AND c.enabled = TRUE
LEFT JOIN security_findings f
    ON f.application_id = a.application_id
GROUP BY
    a.application_id,
    a.application_name,
    a.environment;

-- ============================================================
-- SAMPLE DATA
-- ============================================================

INSERT INTO security_users (
    username,
    email,
    password_hash
)
VALUES
(
    'security_admin',
    'admin@example.com',
    '$argon2id$v=19$m=65536,t=3,p=4$examplehash000000000000000000000'
),
(
    'developer_one',
    'developer@example.com',
    '$argon2id$v=19$m=65536,t=3,p=4$examplehash111111111111111111111'
),
(
    'auditor_one',
    'auditor@example.com',
    '$argon2id$v=19$m=65536,t=3,p=4$examplehash222222222222222222222'
);

INSERT INTO applications (
    application_name,
    base_url,
    environment
)
VALUES
(
    'Enterprise Portal',
    'https://app.example.com',
    'PRODUCTION'
),
(
    'Administration Console',
    'https://admin.example.com',
    'STAGING'
);

INSERT INTO cors_origins (
    application_id,
    origin
)
SELECT application_id, 'https://app.example.com'
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO cors_origins (
    application_id,
    origin
)
SELECT application_id, 'https://admin.example.com'
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO cors_origins (
    application_id,
    origin,
    enabled
)
SELECT application_id, 'https://old.example.com', FALSE
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO security_policies (
    application_id,
    policy_version,
    xss_protection,
    csrf_protection,
    sql_parameterization_required,
    cors_restriction,
    clickjacking_protection,
    security_headers_required,
    force_https
)
SELECT
    application_id,
    1,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE,
    TRUE
FROM applications;

INSERT INTO security_header_policies (
    policy_id,
    header_name,
    header_value
)
SELECT
    p.policy_id,
    h.header_name,
    h.header_value
FROM security_policies p
CROSS JOIN (
    VALUES
    (
        'Content-Security-Policy',
        'default-src ''self''; script-src ''self''; object-src ''none''; frame-ancestors ''none'''
    ),
    (
        'Strict-Transport-Security',
        'max-age=31536000; includeSubDomains'
    ),
    (
        'X-Content-Type-Options',
        'nosniff'
    ),
    (
        'X-Frame-Options',
        'DENY'
    ),
    (
        'Referrer-Policy',
        'strict-origin-when-cross-origin'
    ),
    (
        'Permissions-Policy',
        'camera=(), microphone=(), geolocation=()'
    )
) AS h(header_name, header_value);

INSERT INTO user_sessions (
    user_id,
    csrf_token_hash,
    expires_at
)
SELECT
    user_id,
    SHA256(
        CONVERT_TO('sample-csrf-token', 'UTF8')
    ),
    NOW() + INTERVAL '30 minutes'
FROM security_users
WHERE username = 'developer_one';

-- ============================================================
-- SAMPLE SECURITY REQUESTS
-- ============================================================

INSERT INTO security_requests (
    application_id,
    http_method,
    request_path,
    origin,
    content_type,
    request_size
)
SELECT
    application_id,
    'GET',
    '/api/products',
    'https://app.example.com',
    'application/json',
    500
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO security_requests (
    application_id,
    http_method,
    request_path,
    origin,
    content_type,
    request_size
)
SELECT
    application_id,
    'POST',
    '/api/transfer',
    'https://attacker.example',
    'application/json',
    1200
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO security_requests (
    application_id,
    http_method,
    request_path,
    origin,
    content_type,
    request_size
)
SELECT
    application_id,
    'POST',
    '/api/comments',
    'https://app.example.com',
    'application/json',
    200
FROM applications
WHERE application_name = 'Enterprise Portal';

-- ============================================================
-- SQL SECURITY AUDIT DATA
-- ============================================================

INSERT INTO sql_security_audits (
    application_id,
    query_identifier,
    parameterized,
    rejected,
    database_role
)
SELECT
    application_id,
    'USER_LOOKUP_V1',
    TRUE,
    FALSE,
    'application_reader'
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO sql_security_audits (
    application_id,
    query_identifier,
    parameterized,
    rejected,
    database_role
)
SELECT
    application_id,
    'UNSAFE_DYNAMIC_QUERY',
    FALSE,
    TRUE,
    'application_reader'
FROM applications
WHERE application_name = 'Enterprise Portal';

-- ============================================================
-- SECURITY FINDINGS
-- ============================================================

INSERT INTO security_findings (
    application_id,
    threat,
    severity,
    finding_description
)
SELECT
    application_id,
    'XSS',
    'HIGH',
    'Stored user content requires context-aware output encoding.'
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO security_findings (
    application_id,
    threat,
    severity,
    finding_description,
    remediation_status
)
SELECT
    application_id,
    'SQL_INJECTION',
    'CRITICAL',
    'Legacy dynamic query construction detected.',
    'OPEN'
FROM applications
WHERE application_name = 'Enterprise Portal';

INSERT INTO security_findings (
    application_id,
    threat,
    severity,
    finding_description,
    remediation_status
)
SELECT
    application_id,
    'CLICKJACKING',
    'MEDIUM',
    'Frame restrictions verified.',
    'REMEDIATED'
FROM applications
WHERE application_name = 'Enterprise Portal';

-- Trigger automatically assigns resolved_at.
UPDATE security_findings
SET remediation_status = 'REMEDIATED'
WHERE finding_description = 'Frame restrictions verified.';

-- ============================================================
-- TRANSACTIONAL REQUEST EVALUATION
-- ============================================================

DO $$
DECLARE
    request_record RECORD;
BEGIN
    FOR request_record IN
        SELECT request_id
        FROM security_requests
        ORDER BY request_id
    LOOP
        PERFORM evaluate_request(request_record.request_id);
    END LOOP;
END;
$$;

COMMIT;

-- ============================================================
-- RETRIEVAL QUERIES
-- ============================================================

-- Applications and configured policies.
SELECT
    a.application_name,
    p.policy_version,
    p.xss_protection,
    p.csrf_protection,
    p.sql_parameterization_required,
    p.cors_restriction,
    p.clickjacking_protection
FROM applications a
JOIN security_policies p
    ON p.application_id = a.application_id
ORDER BY a.application_name, p.policy_version;

-- Enabled and disabled CORS origins.
SELECT
    a.application_name,
    c.origin,
    c.enabled
FROM cors_origins c
JOIN applications a
    ON a.application_id = c.application_id
ORDER BY a.application_name, c.origin;

-- ============================================================
-- VALIDATION QUERIES
-- ============================================================

SELECT
    'Allowed origin' AS validation,
    is_origin_allowed(
        a.application_id,
        'https://app.example.com'
    ) AS passed
FROM applications a
WHERE a.application_name = 'Enterprise Portal';

SELECT
    'Rejected origin' AS validation,
    NOT is_origin_allowed(
        a.application_id,
        'https://attacker.example'
    ) AS passed
FROM applications a
WHERE a.application_name = 'Enterprise Portal';

SELECT
    'Valid session' AS validation,
    validate_session(session_id) AS passed
FROM user_sessions
WHERE status = 'ACTIVE';

-- ============================================================
-- AGGREGATION AND REPORTING
-- ============================================================

SELECT *
FROM security_event_summary
ORDER BY application_name, threat, decision;

SELECT *
FROM application_security_posture
ORDER BY application_name;

SELECT
    threat,
    COUNT(*) AS total_events,
    COUNT(*) FILTER (
        WHERE decision = 'BLOCK'
    ) AS blocked_events,
    COUNT(*) FILTER (
        WHERE decision = 'ALLOW'
    ) AS allowed_events
FROM security_events
GROUP BY threat
ORDER BY total_events DESC;

-- ============================================================
-- SECURITY FINDING EVALUATION
-- ============================================================

SELECT
    application_name,
    severity,
    threat,
    finding_description,
    remediation_status,
    detected_at,
    resolved_at
FROM security_findings f
JOIN applications a
    USING (application_id)
ORDER BY
    CASE severity
        WHEN 'CRITICAL' THEN 1
        WHEN 'HIGH' THEN 2
        WHEN 'MEDIUM' THEN 3
        ELSE 4
    END,
    detected_at DESC;

-- ============================================================
-- SQL INJECTION CONTROL REPORT
-- ============================================================

SELECT
    a.application_name,
    COUNT(*) AS total_queries,
    COUNT(*) FILTER (
        WHERE parameterized
    ) AS parameterized_queries,
    COUNT(*) FILTER (
        WHERE NOT parameterized
    ) AS unsafe_queries,
    COUNT(*) FILTER (
        WHERE rejected
    ) AS rejected_queries
FROM sql_security_audits s
JOIN applications a
    USING (application_id)
GROUP BY a.application_name;

-- ============================================================
-- WORKFLOW: EXPIRE SESSIONS
-- ============================================================

UPDATE user_sessions
SET status = 'EXPIRED'
WHERE status = 'ACTIVE'
  AND expires_at <= NOW();

-- ============================================================
-- WORKFLOW: REVOKE A SESSION
-- ============================================================

UPDATE user_sessions
SET
    status = 'REVOKED',
    revoked_at = NOW()
WHERE session_id = (
    SELECT session_id
    FROM user_sessions
    WHERE status = 'ACTIVE'
    ORDER BY created_at
    LIMIT 1
);

-- ============================================================
-- WORKFLOW: SECURITY POLICY CHECK
-- ============================================================

SELECT
    application_name,
    policy_version,
    CASE
        WHEN xss_protection
         AND csrf_protection
         AND sql_parameterization_required
         AND cors_restriction
         AND clickjacking_protection
         AND security_headers_required
         AND force_https
        THEN 'BASELINE_CONFIGURED'
        ELSE 'POLICY_GAP'
    END AS policy_status
FROM applications a
JOIN security_policies p
    USING (application_id);

-- ============================================================
-- OPERATIONAL DATABASE NOTES
-- ============================================================

-- Store password hashes using an approved password hashing
-- implementation such as Argon2id in the application layer.
--
-- Store CSRF token hashes rather than plaintext tokens.
-- Token hashing and comparison should happen in trusted application
-- code using constant-time cryptographic comparison.
--
-- Application database roles should have minimum privileges.
-- The application must use parameterized queries.
--
-- CORS decisions must be made by the HTTP application or gateway.
-- A database policy record does not itself enforce browser behavior.
--
-- CSP and other response headers must be emitted by the HTTP server.
-- Security event records should be written using a restricted role.
--
-- The SQL injection audit table records application assertions;
-- it does not inspect or sanitize arbitrary SQL statements.
--
-- For production, use encrypted transport, managed secret storage,
-- database backups, access monitoring, and retention policies.
