-- ============================================================
-- ENTERPRISE AUTHENTICATION DATABASE
-- PostgreSQL 14+
--
-- Registration, password hashing, login tracking,
-- sessions, cookies, revocation, and account security.
--
-- Password hashing is performed by the application.
-- Password hashes are never generated from plaintext in SQL.
-- Session tokens are hashed before database insertion.
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS authentication;

SET search_path TO authentication, public;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================
-- 1. ENUM TYPES
-- ============================================================

CREATE TYPE account_status AS ENUM (
    'ACTIVE',
    'LOCKED',
    'DISABLED',
    'PENDING_VERIFICATION'
);

CREATE TYPE session_status AS ENUM (
    'ACTIVE',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE authentication_event AS ENUM (
    'REGISTERED',
    'LOGIN_SUCCESS',
    'LOGIN_FAILURE',
    'LOGOUT',
    'PASSWORD_CHANGED',
    'ACCOUNT_LOCKED',
    'ACCOUNT_DISABLED',
    'SESSION_REVOKED'
);

-- ============================================================
-- 2. ACCOUNTS
-- ============================================================

CREATE TABLE accounts (
    account_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    email VARCHAR(254) NOT NULL,

    password_hash TEXT NOT NULL,

    status account_status NOT NULL DEFAULT 'ACTIVE',

    failed_login_attempts INTEGER NOT NULL DEFAULT 0,

    locked_until TIMESTAMPTZ,

    email_verified BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    password_changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_accounts_email UNIQUE (email),

    CONSTRAINT chk_email_format CHECK (
        email = lower(trim(email))
        AND email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    ),

    CONSTRAINT chk_password_hash CHECK (
        length(password_hash) BETWEEN 20 AND 1024
    ),

    CONSTRAINT chk_failed_attempts CHECK (
        failed_login_attempts >= 0
    )
);

CREATE INDEX idx_accounts_status
ON accounts(status);

CREATE INDEX idx_accounts_created
ON accounts(created_at DESC);

-- ============================================================
-- 3. ACCOUNT SECURITY POLICIES
-- ============================================================

CREATE TABLE security_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    policy_name VARCHAR(100) NOT NULL UNIQUE,

    minimum_password_length INTEGER NOT NULL DEFAULT 12,

    maximum_failed_attempts INTEGER NOT NULL DEFAULT 5,

    lock_duration_seconds INTEGER NOT NULL DEFAULT 300,

    session_lifetime_seconds INTEGER NOT NULL DEFAULT 1800,

    require_email_verification BOOLEAN NOT NULL DEFAULT TRUE,

    require_secure_cookie BOOLEAN NOT NULL DEFAULT TRUE,

    require_http_only BOOLEAN NOT NULL DEFAULT TRUE,

    same_site_policy VARCHAR(10) NOT NULL DEFAULT 'Strict',

    allow_concurrent_sessions BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_minimum_password CHECK (
        minimum_password_length BETWEEN 12 AND 1024
    ),

    CONSTRAINT chk_max_attempts CHECK (
        maximum_failed_attempts BETWEEN 1 AND 100
    ),

    CONSTRAINT chk_lock_duration CHECK (
        lock_duration_seconds BETWEEN 1 AND 86400
    ),

    CONSTRAINT chk_session_lifetime CHECK (
        session_lifetime_seconds BETWEEN 60 AND 2592000
    ),

    CONSTRAINT chk_same_site CHECK (
        same_site_policy IN ('Strict', 'Lax', 'None')
    )
);

INSERT INTO security_policies (
    policy_name,
    minimum_password_length,
    maximum_failed_attempts,
    lock_duration_seconds,
    session_lifetime_seconds,
    require_email_verification,
    require_secure_cookie,
    require_http_only,
    same_site_policy,
    allow_concurrent_sessions
)
VALUES (
    'ENTERPRISE_DEFAULT',
    12,
    5,
    300,
    1800,
    TRUE,
    TRUE,
    TRUE,
    'Strict',
    TRUE
);

-- ============================================================
-- 4. USER SESSIONS
-- ============================================================

CREATE TABLE user_sessions (
    session_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    account_id UUID NOT NULL
        REFERENCES accounts(account_id)
        ON DELETE CASCADE,

    token_hash CHAR(64) NOT NULL UNIQUE,

    status session_status NOT NULL DEFAULT 'ACTIVE',

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    last_accessed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    revoked_at TIMESTAMPTZ,

    user_agent VARCHAR(512),

    ip_address INET,

    CONSTRAINT chk_session_expiry CHECK (
        expires_at > created_at
    ),

    CONSTRAINT chk_session_revocation CHECK (
        (status = 'REVOKED' AND revoked_at IS NOT NULL)
        OR
        (status <> 'REVOKED' AND revoked_at IS NULL)
    )
);

CREATE INDEX idx_sessions_account
ON user_sessions(account_id);

CREATE INDEX idx_sessions_expiry
ON user_sessions(expires_at)
WHERE status = 'ACTIVE';

CREATE INDEX idx_sessions_active_account
ON user_sessions(account_id, expires_at)
WHERE status = 'ACTIVE';

-- ============================================================
-- 5. AUTHENTICATION AUDIT LOG
-- ============================================================

CREATE TABLE authentication_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    account_id UUID
        REFERENCES accounts(account_id)
        ON DELETE SET NULL,

    event authentication_event NOT NULL,

    event_time TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    ip_address INET,

    user_agent VARCHAR(512),

    details JSONB NOT NULL DEFAULT '{}'::JSONB,

    CONSTRAINT chk_audit_details CHECK (
        jsonb_typeof(details) = 'object'
    )
);

CREATE INDEX idx_audit_account_time
ON authentication_audit(account_id, event_time DESC);

CREATE INDEX idx_audit_event_time
ON authentication_audit(event, event_time DESC);

CREATE INDEX idx_audit_details
ON authentication_audit USING GIN(details);

-- ============================================================
-- 6. EMAIL VERIFICATION TOKENS
-- ============================================================

CREATE TABLE email_verification_tokens (
    verification_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    account_id UUID NOT NULL
        REFERENCES accounts(account_id)
        ON DELETE CASCADE,

    token_hash CHAR(64) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    CONSTRAINT chk_verification_expiry CHECK (
        expires_at > created_at
    )
);

CREATE INDEX idx_verification_account
ON email_verification_tokens(account_id);

-- ============================================================
-- 7. PASSWORD RESET TOKENS
-- ============================================================

CREATE TABLE password_reset_tokens (
    reset_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    account_id UUID NOT NULL
        REFERENCES accounts(account_id)
        ON DELETE CASCADE,

    token_hash CHAR(64) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    CONSTRAINT chk_reset_expiry CHECK (
        expires_at > created_at
    )
);

CREATE INDEX idx_reset_account
ON password_reset_tokens(account_id);

-- ============================================================
-- 8. AUTOMATIC UPDATED_AT MANAGEMENT
-- ============================================================

CREATE FUNCTION update_account_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_accounts_updated
BEFORE UPDATE ON accounts
FOR EACH ROW
EXECUTE FUNCTION update_account_timestamp();

-- ============================================================
-- 9. AUDIT TRIGGER
-- ============================================================

CREATE FUNCTION audit_account_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status THEN

        INSERT INTO authentication_audit (
            account_id,
            event,
            details
        )
        VALUES (
            NEW.account_id,
            CASE
                WHEN NEW.status = 'LOCKED'
                    THEN 'ACCOUNT_LOCKED'::authentication_event
                WHEN NEW.status = 'DISABLED'
                    THEN 'ACCOUNT_DISABLED'::authentication_event
                ELSE 'SESSION_REVOKED'::authentication_event
            END,
            jsonb_build_object(
                'old_status', OLD.status,
                'new_status', NEW.status
            )
        );

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_account_status_audit
AFTER UPDATE OF status ON accounts
FOR EACH ROW
EXECUTE FUNCTION audit_account_status_change();

-- ============================================================
-- 10. REGISTRATION FUNCTION
-- Password hashing is performed by the application.
-- ============================================================

CREATE FUNCTION register_account(
    p_email TEXT,
    p_password_hash TEXT,
    p_email_verified BOOLEAN DEFAULT FALSE
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_account_id UUID;
BEGIN
    IF p_email IS NULL OR length(trim(p_email)) > 254 THEN
        RAISE EXCEPTION 'Invalid email address';
    END IF;

    IF p_email <> lower(trim(p_email))
       OR p_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN
        RAISE EXCEPTION 'Email must be normalized and valid';
    END IF;

    IF p_password_hash IS NULL
       OR length(p_password_hash) < 20
       OR length(p_password_hash) > 1024
    THEN
        RAISE EXCEPTION 'Invalid password hash';
    END IF;

    INSERT INTO accounts (
        email,
        password_hash,
        email_verified,
        status
    )
    VALUES (
        p_email,
        p_password_hash,
        p_email_verified,
        CASE
            WHEN p_email_verified THEN 'ACTIVE'::account_status
            ELSE 'PENDING_VERIFICATION'::account_status
        END
    )
    RETURNING account_id INTO v_account_id;

    INSERT INTO authentication_audit (
        account_id,
        event
    )
    VALUES (
        v_account_id,
        'REGISTERED'
    );

    RETURN v_account_id;

EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'Account already exists';
END;
$$;

-- ============================================================
-- 11. LOGIN FAILURE PROCESSING
-- ============================================================

CREATE FUNCTION record_login_failure(
    p_account_id UUID,
    p_ip_address INET DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_attempts INTEGER;
    v_limit INTEGER;
    v_lock_seconds INTEGER;
BEGIN
    SELECT
        maximum_failed_attempts,
        lock_duration_seconds
    INTO
        v_limit,
        v_lock_seconds
    FROM security_policies
    WHERE policy_name = 'ENTERPRISE_DEFAULT';

    UPDATE accounts
    SET failed_login_attempts = failed_login_attempts + 1
    WHERE account_id = p_account_id
      AND status = 'ACTIVE'
    RETURNING failed_login_attempts INTO v_attempts;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    INSERT INTO authentication_audit (
        account_id,
        event,
        ip_address,
        details
    )
    VALUES (
        p_account_id,
        'LOGIN_FAILURE',
        p_ip_address,
        jsonb_build_object('failed_attempts', v_attempts)
    );

    IF v_attempts >= v_limit THEN

        UPDATE accounts
        SET
            status = 'LOCKED',
            locked_until =
                CURRENT_TIMESTAMP + make_interval(secs => v_lock_seconds),
            failed_login_attempts = 0
        WHERE account_id = p_account_id;

    END IF;

    RETURN v_attempts;
END;
$$;

-- ============================================================
-- 12. LOGIN SUCCESS PROCESSING
-- ============================================================

CREATE FUNCTION record_login_success(
    p_account_id UUID,
    p_token_hash TEXT,
    p_ip_address INET DEFAULT NULL,
    p_user_agent TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_session_id UUID;
    v_lifetime INTEGER;
    v_status account_status;
    v_verified BOOLEAN;
BEGIN
    SELECT
        a.status,
        a.email_verified,
        sp.session_lifetime_seconds
    INTO
        v_status,
        v_verified,
        v_lifetime
    FROM accounts a
    CROSS JOIN security_policies sp
    WHERE a.account_id = p_account_id
      AND sp.policy_name = 'ENTERPRISE_DEFAULT'
    FOR UPDATE OF a;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account not found';
    END IF;

    IF v_status <> 'ACTIVE' OR NOT v_verified THEN
        RAISE EXCEPTION 'Account is not eligible for login';
    END IF;

    IF p_token_hash IS NULL
       OR p_token_hash !~ '^[0-9a-f]{64}$'
    THEN
        RAISE EXCEPTION 'Invalid session token hash';
    END IF;

    UPDATE accounts
    SET
        failed_login_attempts = 0,
        locked_until = NULL
    WHERE account_id = p_account_id;

    INSERT INTO user_sessions (
        account_id,
        token_hash,
        expires_at,
        ip_address,
        user_agent
    )
    VALUES (
        p_account_id,
        p_token_hash,
        CURRENT_TIMESTAMP + make_interval(secs => v_lifetime),
        p_ip_address,
        p_user_agent
    )
    RETURNING session_id INTO v_session_id;

    INSERT INTO authentication_audit (
        account_id,
        event,
        ip_address
    )
    VALUES (
        p_account_id,
        'LOGIN_SUCCESS',
        p_ip_address
    );

    RETURN v_session_id;
END;
$$;

-- ============================================================
-- 13. SESSION VALIDATION
-- ============================================================

CREATE FUNCTION validate_session(
    p_token_hash TEXT
)
RETURNS TABLE (
    authenticated_account_id UUID,
    authenticated_email TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_token_hash IS NULL
       OR p_token_hash !~ '^[0-9a-f]{64}$'
    THEN
        RETURN;
    END IF;

    RETURN QUERY
    UPDATE user_sessions s
    SET last_accessed_at = CURRENT_TIMESTAMP
    FROM accounts a
    WHERE s.account_id = a.account_id
      AND s.token_hash = p_token_hash
      AND s.status = 'ACTIVE'
      AND s.expires_at > CURRENT_TIMESTAMP
      AND a.status = 'ACTIVE'
      AND a.email_verified = TRUE
    RETURNING a.account_id, a.email;
END;
$$;

-- ============================================================
-- 14. LOGOUT
-- ============================================================

CREATE FUNCTION revoke_session(
    p_token_hash TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_account_id UUID;
BEGIN
    UPDATE user_sessions
    SET
        status = 'REVOKED',
        revoked_at = CURRENT_TIMESTAMP
    WHERE token_hash = p_token_hash
      AND status = 'ACTIVE'
    RETURNING account_id INTO v_account_id;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    INSERT INTO authentication_audit (
        account_id,
        event
    )
    VALUES (
        v_account_id,
        'LOGOUT'
    );

    RETURN TRUE;
END;
$$;

-- ============================================================
-- 15. REVOKE ALL ACCOUNT SESSIONS
-- ============================================================

CREATE FUNCTION revoke_all_sessions(
    p_account_id UUID
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE user_sessions
    SET
        status = 'REVOKED',
        revoked_at = CURRENT_TIMESTAMP
    WHERE account_id = p_account_id
      AND status = 'ACTIVE';

    GET DIAGNOSTICS v_count = ROW_COUNT;

    RETURN v_count;
END;
$$;

-- ============================================================
-- 16. PASSWORD CHANGE
-- ============================================================

CREATE FUNCTION change_password_hash(
    p_account_id UUID,
    p_new_password_hash TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF p_new_password_hash IS NULL
       OR length(p_new_password_hash) < 20
       OR length(p_new_password_hash) > 1024
    THEN
        RAISE EXCEPTION 'Invalid password hash';
    END IF;

    UPDATE accounts
    SET
        password_hash = p_new_password_hash,
        password_changed_at = CURRENT_TIMESTAMP,
        failed_login_attempts = 0,
        locked_until = NULL
    WHERE account_id = p_account_id
      AND status <> 'DISABLED';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account unavailable';
    END IF;

    INSERT INTO authentication_audit (
        account_id,
        event
    )
    VALUES (
        p_account_id,
        'PASSWORD_CHANGED'
    );

    v_count := revoke_all_sessions(p_account_id);

    RETURN v_count;
END;
$$;

-- ============================================================
-- 17. EXPIRED SESSION CLEANUP
-- ============================================================

CREATE PROCEDURE cleanup_expired_sessions()
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE user_sessions
    SET status = 'EXPIRED'
    WHERE status = 'ACTIVE'
      AND expires_at <= CURRENT_TIMESTAMP;

    DELETE FROM user_sessions
    WHERE status IN ('EXPIRED', 'REVOKED')
      AND created_at < CURRENT_TIMESTAMP - INTERVAL '30 days';
END;
$$;

-- ============================================================
-- 18. ACCOUNT SECURITY REPORT
-- ============================================================

CREATE VIEW account_security_report AS
SELECT
    a.account_id,
    a.email,
    a.status,
    a.email_verified,
    a.failed_login_attempts,
    a.locked_until,
    a.created_at,
    a.password_changed_at,

    COUNT(s.session_id) FILTER (
        WHERE s.status = 'ACTIVE'
          AND s.expires_at > CURRENT_TIMESTAMP
    ) AS active_sessions,

    MAX(s.last_accessed_at) AS last_session_activity

FROM accounts a

LEFT JOIN user_sessions s
    ON s.account_id = a.account_id

GROUP BY
    a.account_id,
    a.email,
    a.status,
    a.email_verified,
    a.failed_login_attempts,
    a.locked_until,
    a.created_at,
    a.password_changed_at;

-- ============================================================
-- 19. AUTHENTICATION ACTIVITY REPORT
-- ============================================================

CREATE VIEW authentication_activity_report AS
SELECT
    event,
    COUNT(*) AS event_count,
    COUNT(DISTINCT account_id) AS affected_accounts,
    MAX(event_time) AS latest_event

FROM authentication_audit

GROUP BY event;

-- ============================================================
-- 20. SAMPLE DATA
-- ============================================================

-- These hashes are demonstration records.
-- Production password hashes must be generated by the application.

INSERT INTO accounts (
    email,
    password_hash,
    status,
    email_verified
)
VALUES
(
    'admin@example.com',
    '$pbkdf2_sha256$600000$demonstration_hash_admin',
    'ACTIVE',
    TRUE
),
(
    'developer@example.com',
    '$pbkdf2_sha256$600000$demonstration_hash_developer',
    'ACTIVE',
    TRUE
),
(
    'locked@example.com',
    '$pbkdf2_sha256$600000$demonstration_hash_locked',
    'LOCKED',
    TRUE
),
(
    'pending@example.com',
    '$pbkdf2_sha256$600000$demonstration_hash_pending',
    'PENDING_VERIFICATION',
    FALSE
),
(
    'disabled@example.com',
    '$pbkdf2_sha256$600000$demonstration_hash_disabled',
    'DISABLED',
    TRUE
);

INSERT INTO authentication_audit (
    account_id,
    event,
    details
)
SELECT
    account_id,
    'REGISTERED',
    jsonb_build_object('source', 'sample_data')
FROM accounts;

-- ============================================================
-- 21. SAMPLE SESSIONS
-- ============================================================

INSERT INTO user_sessions (
    account_id,
    token_hash,
    status,
    expires_at,
    user_agent
)
SELECT
    account_id,
    encode(digest(email, 'sha256'), 'hex'),
    'ACTIVE',
    CURRENT_TIMESTAMP + INTERVAL '30 minutes',
    'Enterprise Application'
FROM accounts
WHERE email = 'developer@example.com';

INSERT INTO user_sessions (
    account_id,
    token_hash,
    status,
    expires_at,
    revoked_at
)
SELECT
    account_id,
    encode(digest(email || '-revoked', 'sha256'), 'hex'),
    'REVOKED',
    CURRENT_TIMESTAMP + INTERVAL '30 minutes',
    CURRENT_TIMESTAMP
FROM accounts
WHERE email = 'admin@example.com';

-- ============================================================
-- 22. RETRIEVAL QUERIES
-- ============================================================

SELECT *
FROM accounts
ORDER BY created_at DESC;

SELECT *
FROM account_security_report
ORDER BY email;

SELECT *
FROM authentication_activity_report
ORDER BY event;

-- ============================================================
-- 23. VALIDATION QUERIES
-- ============================================================

-- Accounts with incomplete verification.

SELECT account_id, email, status
FROM accounts
WHERE email_verified = FALSE;

-- Accounts with excessive failed attempts.

SELECT account_id, email, failed_login_attempts
FROM accounts
WHERE failed_login_attempts >= 3;

-- Expired active sessions.

SELECT session_id, account_id, expires_at
FROM user_sessions
WHERE status = 'ACTIVE'
  AND expires_at <= CURRENT_TIMESTAMP;

-- Duplicate token hashes should return no records.

SELECT token_hash, COUNT(*)
FROM user_sessions
GROUP BY token_hash
HAVING COUNT(*) > 1;

-- ============================================================
-- 24. AGGREGATION QUERIES
-- ============================================================

SELECT
    status,
    COUNT(*) AS account_count
FROM accounts
GROUP BY status
ORDER BY status;

SELECT
    DATE_TRUNC('day', event_time) AS event_day,
    event,
    COUNT(*) AS total
FROM authentication_audit
GROUP BY event_day, event
ORDER BY event_day DESC, event;

SELECT
    account_id,
    COUNT(*) FILTER (
        WHERE status = 'ACTIVE'
    ) AS active_sessions,
    COUNT(*) FILTER (
        WHERE status = 'REVOKED'
    ) AS revoked_sessions
FROM user_sessions
GROUP BY account_id;

-- ============================================================
-- 25. CTE-BASED SECURITY EVALUATION
-- ============================================================

WITH session_counts AS (
    SELECT
        account_id,
        COUNT(*) FILTER (
            WHERE status = 'ACTIVE'
              AND expires_at > CURRENT_TIMESTAMP
        ) AS active_sessions
    FROM user_sessions
    GROUP BY account_id
),
account_evaluation AS (
    SELECT
        a.account_id,
        a.email,
        a.status,
        a.email_verified,
        COALESCE(sc.active_sessions, 0) AS active_sessions,
        CASE
            WHEN a.status <> 'ACTIVE'
                THEN 'DENIED_ACCOUNT_STATUS'
            WHEN NOT a.email_verified
                THEN 'DENIED_UNVERIFIED_EMAIL'
            WHEN a.locked_until > CURRENT_TIMESTAMP
                THEN 'DENIED_LOCKOUT'
            ELSE 'ACCOUNT_ELIGIBLE'
        END AS eligibility
    FROM accounts a
    LEFT JOIN session_counts sc
        ON sc.account_id = a.account_id
)
SELECT *
FROM account_evaluation
ORDER BY email;

-- ============================================================
-- 26. WORKFLOW TRANSACTION
-- Demonstrates account lockout and audit consistency.
-- ============================================================

BEGIN;

DO $$
DECLARE
    v_account_id UUID;
BEGIN
    SELECT account_id
    INTO v_account_id
    FROM accounts
    WHERE email = 'developer@example.com'
    FOR UPDATE;

    IF v_account_id IS NULL THEN
        RAISE EXCEPTION 'Sample account missing';
    END IF;

    PERFORM record_login_failure(
        v_account_id,
        '127.0.0.1'::INET
    );
END;
$$;

COMMIT;

-- ============================================================
-- 27. LOGIN FAILURE MONITORING
-- ============================================================

SELECT
    a.email,
    COUNT(*) AS failed_logins,
    MAX(l.event_time) AS latest_failure

FROM authentication_audit l

JOIN accounts a
    ON a.account_id = l.account_id

WHERE l.event = 'LOGIN_FAILURE'
  AND l.event_time >= CURRENT_TIMESTAMP - INTERVAL '24 hours'

GROUP BY a.email
ORDER BY failed_logins DESC;

-- ============================================================
-- 28. SESSION MANAGEMENT TRANSACTION
-- ============================================================

BEGIN;

SELECT revoke_all_sessions(account_id)
FROM accounts
WHERE email = 'developer@example.com';

COMMIT;

-- ============================================================
-- 29. COOKIE SECURITY POLICY
-- Cookie values are issued and validated by the application.
-- The database stores only session token hashes.
-- ============================================================

SELECT
    policy_name,
    session_lifetime_seconds,
    require_secure_cookie,
    require_http_only,
    same_site_policy,
    allow_concurrent_sessions
FROM security_policies;

-- ============================================================
-- 30. CLEANUP EXECUTION
-- ============================================================

CALL cleanup_expired_sessions();

-- ============================================================
-- 31. FINAL REPORT
-- ============================================================

SELECT
    (SELECT COUNT(*) FROM accounts) AS total_accounts,

    (SELECT COUNT(*)
     FROM accounts
     WHERE status = 'ACTIVE') AS active_accounts,

    (SELECT COUNT(*)
     FROM accounts
     WHERE status = 'LOCKED') AS locked_accounts,

    (SELECT COUNT(*)
     FROM accounts
     WHERE status = 'DISABLED') AS disabled_accounts,

    (SELECT COUNT(*)
     FROM user_sessions
     WHERE status = 'ACTIVE'
       AND expires_at > CURRENT_TIMESTAMP) AS active_sessions,

    (SELECT COUNT(*)
     FROM authentication_audit) AS audit_events;

COMMIT;
