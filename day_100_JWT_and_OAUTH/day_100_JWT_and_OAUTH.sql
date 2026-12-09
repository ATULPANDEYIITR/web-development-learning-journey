/*
===============================================================================
JWT AND OAUTH 2.0 IDENTITY MANAGEMENT DATABASE
===============================================================================

PostgreSQL 15+

Domain coverage:
1. Identity providers and federated identities
2. Users and OAuth clients
3. Redirect URI registration
4. OAuth scopes and client permissions
5. User consent
6. Authorization-code lifecycle
7. PKCE metadata
8. Access-token registration and revocation
9. Refresh-token families and rotation
10. Replay detection
11. Security audit events
12. OAuth token exchange
13. Token eligibility and reporting

Security design:
- Raw access and refresh credentials are never stored.
- SHA-256 token digests are stored for lookup.
- Authorization codes are single-use.
- Refresh-token rotation is transactional.
- Refresh-token reuse revokes the token family.
- Client redirect URIs must be registered.
- Database constraints enforce important state invariants.

The application must perform actual JWT cryptographic signing,
signature validation, PKCE SHA-256 computation and TLS enforcement.
PostgreSQL stores the resulting security state.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS identity;

SET search_path TO identity, public;

-- ============================================================================
-- ENUMERATIONS
-- ============================================================================

CREATE TYPE identity.client_type AS ENUM (
    'PUBLIC',
    'CONFIDENTIAL'
);

CREATE TYPE identity.provider_type AS ENUM (
    'GOOGLE',
    'GITHUB',
    'MICROSOFT'
);

CREATE TYPE identity.consent_status AS ENUM (
    'GRANTED',
    'REVOKED'
);

CREATE TYPE identity.authorization_status AS ENUM (
    'ISSUED',
    'CONSUMED',
    'EXPIRED',
    'DENIED'
);

CREATE TYPE identity.token_status AS ENUM (
    'ACTIVE',
    'REVOKED',
    'EXPIRED'
);

CREATE TYPE identity.grant_type AS ENUM (
    'AUTHORIZATION_CODE',
    'REFRESH_TOKEN'
);

CREATE TYPE identity.security_event_type AS ENUM (
    'LOGIN_SUCCESS',
    'LOGIN_FAILURE',
    'CONSENT_GRANTED',
    'CONSENT_REVOKED',
    'AUTHORIZATION_CODE_ISSUED',
    'AUTHORIZATION_CODE_CONSUMED',
    'TOKEN_ISSUED',
    'TOKEN_REFRESHED',
    'TOKEN_REVOKED',
    'TOKEN_REPLAY_DETECTED',
    'SOCIAL_IDENTITY_LINKED',
    'INVALID_CLIENT',
    'INVALID_REDIRECT',
    'PKCE_FAILURE'
);

-- ============================================================================
-- USERS
-- ============================================================================

CREATE TABLE identity.app_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    external_subject UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    email VARCHAR(320) NOT NULL UNIQUE,

    display_name VARCHAR(150) NOT NULL,

    email_verified BOOLEAN NOT NULL DEFAULT FALSE,

    account_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_email CHECK (
        email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
    ),

    CONSTRAINT valid_display_name CHECK (
        length(trim(display_name)) BETWEEN 1 AND 150
    )
);

CREATE INDEX idx_app_users_active
ON identity.app_users(user_id)
WHERE account_active = TRUE;

-- ============================================================================
-- IDENTITY PROVIDERS
-- ============================================================================

CREATE TABLE identity.identity_providers (
    provider_id SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    provider_name identity.provider_type NOT NULL UNIQUE,

    issuer_url TEXT NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_provider_issuer CHECK (
        issuer_url ~ '^https://'
    )
);

-- ============================================================================
-- FEDERATED IDENTITIES
-- ============================================================================

CREATE TABLE identity.federated_identities (
    identity_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    user_id BIGINT NOT NULL
        REFERENCES identity.app_users(user_id)
        ON DELETE RESTRICT,

    provider_id SMALLINT NOT NULL
        REFERENCES identity.identity_providers(provider_id)
        ON DELETE RESTRICT,

    provider_subject VARCHAR(255) NOT NULL,

    provider_email VARCHAR(320),

    provider_email_verified BOOLEAN NOT NULL DEFAULT FALSE,

    linked_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    last_authenticated_at TIMESTAMPTZ,

    CONSTRAINT unique_provider_subject
        UNIQUE(provider_id, provider_subject)
);

CREATE INDEX idx_federated_user
ON identity.federated_identities(user_id);

-- ============================================================================
-- OAUTH CLIENTS
-- ============================================================================

CREATE TABLE identity.oauth_clients (
    client_id VARCHAR(100) PRIMARY KEY,

    client_name VARCHAR(150) NOT NULL,

    client_type identity.client_type NOT NULL,

    client_secret_hash TEXT,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    access_token_ttl_seconds INTEGER NOT NULL DEFAULT 900,

    refresh_token_ttl_seconds INTEGER NOT NULL DEFAULT 604800,

    require_pkce BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_client_id CHECK (
        client_id ~ '^[A-Za-z0-9_-]{3,100}$'
    ),

    CONSTRAINT valid_token_ttl CHECK (
        access_token_ttl_seconds BETWEEN 60 AND 3600
        AND refresh_token_ttl_seconds BETWEEN 300 AND 2592000
    ),

    CONSTRAINT confidential_client_secret CHECK (
        (
            client_type = 'PUBLIC'
            AND client_secret_hash IS NULL
        )
        OR
        (
            client_type = 'CONFIDENTIAL'
            AND client_secret_hash IS NOT NULL
        )
    )
);

-- ============================================================================
-- REDIRECT URI REGISTRY
-- ============================================================================

CREATE TABLE identity.oauth_redirect_uris (
    redirect_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE CASCADE,

    redirect_uri TEXT NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_client_redirect
        UNIQUE(client_id, redirect_uri),

    CONSTRAINT valid_redirect_protocol CHECK (
        redirect_uri ~ '^https://'
        OR redirect_uri ~ '^http://localhost([:/]|$)'
    )
);

CREATE INDEX idx_redirect_client_active
ON identity.oauth_redirect_uris(client_id)
WHERE active = TRUE;

-- ============================================================================
-- OAUTH SCOPES
-- ============================================================================

CREATE TABLE identity.oauth_scopes (
    scope_id SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    scope_name VARCHAR(100) NOT NULL UNIQUE,

    description TEXT NOT NULL,

    privileged BOOLEAN NOT NULL DEFAULT FALSE,

    CONSTRAINT valid_scope_name CHECK (
        scope_name ~ '^[a-z][a-z0-9:_-]{0,99}$'
    )
);

CREATE TABLE identity.client_allowed_scopes (
    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE CASCADE,

    scope_id SMALLINT NOT NULL
        REFERENCES identity.oauth_scopes(scope_id)
        ON DELETE RESTRICT,

    PRIMARY KEY(client_id, scope_id)
);

-- ============================================================================
-- USER CONSENT
-- ============================================================================

CREATE TABLE identity.user_consents (
    consent_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    user_id BIGINT NOT NULL
        REFERENCES identity.app_users(user_id)
        ON DELETE RESTRICT,

    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE RESTRICT,

    scope_id SMALLINT NOT NULL
        REFERENCES identity.oauth_scopes(scope_id)
        ON DELETE RESTRICT,

    status identity.consent_status NOT NULL,

    granted_at TIMESTAMPTZ,

    revoked_at TIMESTAMPTZ,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT unique_user_client_scope
        UNIQUE(user_id, client_id, scope_id),

    CONSTRAINT valid_consent_dates CHECK (
        (
            status = 'GRANTED'
            AND granted_at IS NOT NULL
            AND revoked_at IS NULL
        )
        OR
        (
            status = 'REVOKED'
            AND revoked_at IS NOT NULL
        )
    )
);

CREATE INDEX idx_consents_active
ON identity.user_consents(user_id, client_id)
WHERE status = 'GRANTED';

-- ============================================================================
-- AUTHORIZATION REQUESTS
-- ============================================================================

CREATE TABLE identity.oauth_authorization_codes (
    authorization_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    code_hash CHAR(64) NOT NULL UNIQUE,

    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE RESTRICT,

    user_id BIGINT NOT NULL
        REFERENCES identity.app_users(user_id)
        ON DELETE RESTRICT,

    redirect_uri TEXT NOT NULL,

    state_hash CHAR(64) NOT NULL,

    pkce_challenge VARCHAR(128) NOT NULL,

    pkce_method VARCHAR(10) NOT NULL DEFAULT 'S256',

    status identity.authorization_status NOT NULL DEFAULT 'ISSUED',

    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    CONSTRAINT valid_code_expiration CHECK (
        expires_at > issued_at
        AND expires_at <= issued_at + INTERVAL '10 minutes'
    ),

    CONSTRAINT valid_pkce_method CHECK (
        pkce_method = 'S256'
    ),

    CONSTRAINT valid_code_status CHECK (
        (
            status = 'ISSUED'
            AND consumed_at IS NULL
        )
        OR
        (
            status = 'CONSUMED'
            AND consumed_at IS NOT NULL
        )
        OR
        status IN ('EXPIRED', 'DENIED')
    )
);

CREATE INDEX idx_authorization_code_client
ON identity.oauth_authorization_codes(client_id, status);

CREATE INDEX idx_authorization_expiration
ON identity.oauth_authorization_codes(expires_at)
WHERE status = 'ISSUED';

CREATE TABLE identity.authorization_code_scopes (
    authorization_id BIGINT NOT NULL
        REFERENCES identity.oauth_authorization_codes(authorization_id)
        ON DELETE CASCADE,

    scope_id SMALLINT NOT NULL
        REFERENCES identity.oauth_scopes(scope_id)
        ON DELETE RESTRICT,

    PRIMARY KEY(authorization_id, scope_id)
);

-- ============================================================================
-- TOKEN FAMILIES
-- ============================================================================

CREATE TABLE identity.refresh_token_families (
    family_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id BIGINT NOT NULL
        REFERENCES identity.app_users(user_id)
        ON DELETE RESTRICT,

    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE RESTRICT,

    revoked BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    revoked_at TIMESTAMPTZ,

    CONSTRAINT valid_family_revocation CHECK (
        (
            revoked = FALSE
            AND revoked_at IS NULL
        )
        OR
        (
            revoked = TRUE
            AND revoked_at IS NOT NULL
        )
    )
);

CREATE INDEX idx_refresh_family_user
ON identity.refresh_token_families(user_id, client_id);

-- ============================================================================
-- ACCESS TOKENS
-- ============================================================================

CREATE TABLE identity.access_tokens (
    token_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    jti UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),

    token_hash CHAR(64) NOT NULL UNIQUE,

    user_id BIGINT NOT NULL
        REFERENCES identity.app_users(user_id)
        ON DELETE RESTRICT,

    client_id VARCHAR(100) NOT NULL
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE RESTRICT,

    issuer TEXT NOT NULL,

    audience TEXT NOT NULL,

    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    status identity.token_status NOT NULL DEFAULT 'ACTIVE',

    revoked_at TIMESTAMPTZ,

    CONSTRAINT valid_access_token_lifetime CHECK (
        expires_at > issued_at
    ),

    CONSTRAINT valid_access_revocation CHECK (
        (
            status = 'ACTIVE'
            AND revoked_at IS NULL
        )
        OR
        (
            status = 'REVOKED'
            AND revoked_at IS NOT NULL
        )
        OR
        status = 'EXPIRED'
    )
);

CREATE INDEX idx_access_user_active
ON identity.access_tokens(user_id, expires_at)
WHERE status = 'ACTIVE';

CREATE INDEX idx_access_expiration
ON identity.access_tokens(expires_at);

CREATE TABLE identity.access_token_scopes (
    token_id BIGINT NOT NULL
        REFERENCES identity.access_tokens(token_id)
        ON DELETE CASCADE,

    scope_id SMALLINT NOT NULL
        REFERENCES identity.oauth_scopes(scope_id)
        ON DELETE RESTRICT,

    PRIMARY KEY(token_id, scope_id)
);

-- ============================================================================
-- REFRESH TOKENS
-- ============================================================================

CREATE TABLE identity.refresh_tokens (
    refresh_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    token_hash CHAR(64) NOT NULL UNIQUE,

    family_id UUID NOT NULL
        REFERENCES identity.refresh_token_families(family_id)
        ON DELETE RESTRICT,

    parent_refresh_id BIGINT
        REFERENCES identity.refresh_tokens(refresh_id)
        ON DELETE RESTRICT,

    status identity.token_status NOT NULL DEFAULT 'ACTIVE',

    issued_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    expires_at TIMESTAMPTZ NOT NULL,

    consumed_at TIMESTAMPTZ,

    replaced_by BIGINT
        REFERENCES identity.refresh_tokens(refresh_id)
        ON DELETE RESTRICT,

    CONSTRAINT valid_refresh_expiration CHECK (
        expires_at > issued_at
    ),

    CONSTRAINT valid_refresh_state CHECK (
        (
            status = 'ACTIVE'
            AND consumed_at IS NULL
            AND replaced_by IS NULL
        )
        OR
        (
            status = 'REVOKED'
            AND consumed_at IS NOT NULL
        )
        OR
        status = 'EXPIRED'
    ),

    CONSTRAINT no_self_replacement CHECK (
        replaced_by IS NULL OR replaced_by <> refresh_id
    )
);

CREATE INDEX idx_refresh_family_status
ON identity.refresh_tokens(family_id, status);

CREATE INDEX idx_refresh_active_expiration
ON identity.refresh_tokens(expires_at)
WHERE status = 'ACTIVE';

CREATE UNIQUE INDEX idx_refresh_single_active_family
ON identity.refresh_tokens(family_id)
WHERE status = 'ACTIVE';

-- ============================================================================
-- REFRESH TOKEN SCOPES
-- ============================================================================

CREATE TABLE identity.refresh_token_scopes (
    refresh_id BIGINT NOT NULL
        REFERENCES identity.refresh_tokens(refresh_id)
        ON DELETE CASCADE,

    scope_id SMALLINT NOT NULL
        REFERENCES identity.oauth_scopes(scope_id)
        ON DELETE RESTRICT,

    PRIMARY KEY(refresh_id, scope_id)
);

-- ============================================================================
-- SECURITY AUDIT EVENTS
-- ============================================================================

CREATE TABLE identity.security_audit_events (
    event_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    event_type identity.security_event_type NOT NULL,

    user_id BIGINT
        REFERENCES identity.app_users(user_id)
        ON DELETE SET NULL,

    client_id VARCHAR(100)
        REFERENCES identity.oauth_clients(client_id)
        ON DELETE SET NULL,

    correlation_id UUID NOT NULL DEFAULT gen_random_uuid(),

    ip_address INET,

    user_agent TEXT,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    occurred_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_audit_type_time
ON identity.security_audit_events(event_type, occurred_at DESC);

CREATE INDEX idx_audit_user_time
ON identity.security_audit_events(user_id, occurred_at DESC);

CREATE INDEX idx_audit_details
ON identity.security_audit_events
USING GIN(details);

-- ============================================================================
-- UPDATED_AT TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION identity.update_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_user_updated_at
BEFORE UPDATE ON identity.app_users
FOR EACH ROW
EXECUTE FUNCTION identity.update_timestamp();

-- ============================================================================
-- AUTHORIZATION CODE CONSUMPTION
-- ============================================================================

CREATE OR REPLACE FUNCTION identity.consume_authorization_code(
    p_code_hash CHAR(64),
    p_client_id VARCHAR(100),
    p_redirect_uri TEXT
)
RETURNS TABLE (
    authorization_id BIGINT,
    user_id BIGINT,
    client_id VARCHAR(100)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_code identity.oauth_authorization_codes%ROWTYPE;
BEGIN
    SELECT *
    INTO v_code
    FROM identity.oauth_authorization_codes
    WHERE code_hash = p_code_hash
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown authorization code'
            USING ERRCODE = '22023';
    END IF;

    IF v_code.status <> 'ISSUED' THEN
        RAISE EXCEPTION 'Authorization code already consumed or invalid'
            USING ERRCODE = '22023';
    END IF;

    IF v_code.expires_at <= CURRENT_TIMESTAMP THEN
        UPDATE identity.oauth_authorization_codes
        SET status = 'EXPIRED'
        WHERE code_hash = p_code_hash;

        RAISE EXCEPTION 'Authorization code expired'
            USING ERRCODE = '22023';
    END IF;

    IF v_code.client_id <> p_client_id THEN
        RAISE EXCEPTION 'OAuth client mismatch'
            USING ERRCODE = '22023';
    END IF;

    IF v_code.redirect_uri <> p_redirect_uri THEN
        RAISE EXCEPTION 'Redirect URI mismatch'
            USING ERRCODE = '22023';
    END IF;

    UPDATE identity.oauth_authorization_codes
    SET status = 'CONSUMED',
        consumed_at = CURRENT_TIMESTAMP
    WHERE code_hash = p_code_hash;

    RETURN QUERY
    SELECT
        v_code.authorization_id,
        v_code.user_id,
        v_code.client_id;
END;
$$;

-- ============================================================================
-- REFRESH TOKEN FAMILY REVOCATION
-- ============================================================================

CREATE OR REPLACE FUNCTION identity.revoke_refresh_family(
    p_family_id UUID
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE identity.refresh_token_families
    SET revoked = TRUE,
        revoked_at = CURRENT_TIMESTAMP
    WHERE family_id = p_family_id
      AND revoked = FALSE;

    UPDATE identity.refresh_tokens
    SET status = 'REVOKED',
        consumed_at = COALESCE(consumed_at, CURRENT_TIMESTAMP)
    WHERE family_id = p_family_id
      AND status = 'ACTIVE';

    GET DIAGNOSTICS v_count = ROW_COUNT;

    RETURN v_count;
END;
$$;

-- ============================================================================
-- ATOMIC REFRESH TOKEN ROTATION
-- ============================================================================

CREATE OR REPLACE FUNCTION identity.rotate_refresh_token(
    p_token_hash CHAR(64),
    p_new_token_hash CHAR(64)
)
RETURNS TABLE (
    new_refresh_id BIGINT,
    family_id UUID,
    user_id BIGINT,
    client_id VARCHAR(100)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_old identity.refresh_tokens%ROWTYPE;
    v_family identity.refresh_token_families%ROWTYPE;
    v_new_id BIGINT;
BEGIN
    SELECT rt.*
    INTO v_old
    FROM identity.refresh_tokens rt
    WHERE rt.token_hash = p_token_hash
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Unknown refresh token'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_family
    FROM identity.refresh_token_families
    WHERE refresh_token_families.family_id = v_old.family_id
    FOR UPDATE;

    IF NOT FOUND OR v_family.revoked THEN
        RAISE EXCEPTION 'Refresh token family revoked'
            USING ERRCODE = '22023';
    END IF;

    -- Reuse of a previously consumed token indicates possible theft.
    IF v_old.status <> 'ACTIVE' THEN
        PERFORM identity.revoke_refresh_family(v_old.family_id);

        INSERT INTO identity.security_audit_events (
            event_type,
            user_id,
            client_id,
            details
        )
        VALUES (
            'TOKEN_REPLAY_DETECTED',
            v_family.user_id,
            v_family.client_id,
            jsonb_build_object(
                'family_id', v_old.family_id,
                'refresh_id', v_old.refresh_id
            )
        );

        RAISE EXCEPTION 'Refresh token replay detected'
            USING ERRCODE = '22023';
    END IF;

    IF v_old.expires_at <= CURRENT_TIMESTAMP THEN
        UPDATE identity.refresh_tokens
        SET status = 'EXPIRED'
        WHERE refresh_id = v_old.refresh_id;

        RAISE EXCEPTION 'Refresh token expired'
            USING ERRCODE = '22023';
    END IF;

    -- Copy the identity and client information from the token family.
    UPDATE identity.refresh_tokens
    SET status = 'REVOKED',
        consumed_at = CURRENT_TIMESTAMP
    WHERE refresh_id = v_old.refresh_id;

    INSERT INTO identity.refresh_tokens (
        token_hash,
        family_id,
        parent_refresh_id,
        status,
        issued_at,
        expires_at
    )
    VALUES (
        p_new_token_hash,
        v_old.family_id,
        v_old.refresh_id,
        'ACTIVE',
        CURRENT_TIMESTAMP,
        CURRENT_TIMESTAMP + INTERVAL '7 days'
    )
    RETURNING refresh_id INTO v_new_id;

    UPDATE identity.refresh_tokens
    SET replaced_by = v_new_id
    WHERE refresh_id = v_old.refresh_id;

    INSERT INTO identity.refresh_token_scopes (
        refresh_id,
        scope_id
    )
    SELECT
        v_new_id,
        scope_id
    FROM identity.refresh_token_scopes
    WHERE refresh_id = v_old.refresh_id;

    INSERT INTO identity.security_audit_events (
        event_type,
        user_id,
        client_id,
        details
    )
    VALUES (
        'TOKEN_REFRESHED',
        v_family.user_id,
        v_family.client_id,
        jsonb_build_object(
            'old_refresh_id', v_old.refresh_id,
            'new_refresh_id', v_new_id,
            'family_id', v_old.family_id
        )
    );

    RETURN QUERY
    SELECT
        v_new_id,
        v_old.family_id,
        v_family.user_id,
        v_family.client_id;
END;
$$;

-- ============================================================================
-- ACCESS TOKEN ELIGIBILITY
-- ============================================================================

CREATE OR REPLACE FUNCTION identity.is_access_token_eligible(
    p_token_hash CHAR(64),
    p_audience TEXT,
    p_required_scope VARCHAR(100)
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_token identity.access_tokens%ROWTYPE;
BEGIN
    SELECT *
    INTO v_token
    FROM identity.access_tokens
    WHERE token_hash = p_token_hash;

    IF NOT FOUND THEN
        RETURN FALSE;
    END IF;

    IF v_token.status <> 'ACTIVE' THEN
        RETURN FALSE;
    END IF;

    IF v_token.expires_at <= CURRENT_TIMESTAMP THEN
        RETURN FALSE;
    END IF;

    IF v_token.audience <> p_audience THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
        FROM identity.access_token_scopes ats
        JOIN identity.oauth_scopes s
          ON s.scope_id = ats.scope_id
        WHERE ats.token_id = v_token.token_id
          AND s.scope_name = p_required_scope
    );
END;
$$;

-- ============================================================================
-- CONSENT VALIDATION
-- ============================================================================

CREATE OR REPLACE VIEW identity.active_user_consents AS
SELECT
    uc.consent_id,
    u.user_id,
    u.email,
    c.client_id,
    c.client_name,
    s.scope_name,
    s.privileged,
    uc.granted_at
FROM identity.user_consents uc
JOIN identity.app_users u
    ON u.user_id = uc.user_id
JOIN identity.oauth_clients c
    ON c.client_id = uc.client_id
JOIN identity.oauth_scopes s
    ON s.scope_id = uc.scope_id
WHERE uc.status = 'GRANTED'
  AND u.account_active = TRUE
  AND c.enabled = TRUE;

-- ============================================================================
-- TOKEN INVENTORY VIEW
-- ============================================================================

CREATE OR REPLACE VIEW identity.token_inventory AS
SELECT
    u.user_id,
    u.email,
    c.client_id,
    c.client_name,
    COUNT(at.token_id) FILTER (
        WHERE at.status = 'ACTIVE'
          AND at.expires_at > CURRENT_TIMESTAMP
    ) AS active_access_tokens,
    COUNT(DISTINCT rf.family_id) FILTER (
        WHERE rf.revoked = FALSE
    ) AS active_refresh_families
FROM identity.app_users u
LEFT JOIN identity.access_tokens at
    ON at.user_id = u.user_id
LEFT JOIN identity.oauth_clients c
    ON c.client_id = at.client_id
LEFT JOIN identity.refresh_token_families rf
    ON rf.user_id = u.user_id
GROUP BY
    u.user_id,
    u.email,
    c.client_id,
    c.client_name;

-- ============================================================================
-- SAMPLE USERS
-- ============================================================================

INSERT INTO identity.app_users (
    email,
    display_name,
    email_verified
)
VALUES
    ('employee@example.com', 'Enterprise Employee', TRUE),
    ('admin@example.com', 'Identity Administrator', TRUE),
    ('unverified@example.com', 'Unverified User', FALSE);

-- ============================================================================
-- SAMPLE IDENTITY PROVIDERS
-- ============================================================================

INSERT INTO identity.identity_providers (
    provider_name,
    issuer_url
)
VALUES
    ('GOOGLE', 'https://accounts.google.com'),
    ('GITHUB', 'https://github.com'),
    ('MICROSOFT', 'https://login.microsoftonline.com');

-- ============================================================================
-- SAMPLE SOCIAL IDENTITIES
-- ============================================================================

INSERT INTO identity.federated_identities (
    user_id,
    provider_id,
    provider_subject,
    provider_email,
    provider_email_verified
)
SELECT
    u.user_id,
    p.provider_id,
    'google-sub-employee-001',
    u.email,
    TRUE
FROM identity.app_users u
JOIN identity.identity_providers p
    ON p.provider_name = 'GOOGLE'
WHERE u.email = 'employee@example.com';

-- ============================================================================
-- SAMPLE CLIENTS
-- ============================================================================

INSERT INTO identity.oauth_clients (
    client_id,
    client_name,
    client_type,
    client_secret_hash
)
VALUES
    (
        'enterprise-web',
        'Enterprise Web Portal',
        'PUBLIC',
        NULL
    ),
    (
        'internal-service',
        'Internal Service',
        'CONFIDENTIAL',
        encode(
            sha256(convert_to('demonstration-client-secret', 'UTF8')),
            'hex'
        )
    );

INSERT INTO identity.oauth_redirect_uris (
    client_id,
    redirect_uri
)
VALUES
    (
        'enterprise-web',
        'https://portal.example.com/callback'
    ),
    (
        'internal-service',
        'https://service.example.com/oauth/callback'
    );

-- ============================================================================
-- SAMPLE SCOPES
-- ============================================================================

INSERT INTO identity.oauth_scopes (
    scope_name,
    description,
    privileged
)
VALUES
    ('profile:read', 'Read account profile', FALSE),
    ('profile:write', 'Update account profile', FALSE),
    ('orders:read', 'Read orders', FALSE),
    ('orders:write', 'Create or update orders', FALSE),
    ('admin:write', 'Perform administrative operations', TRUE);

INSERT INTO identity.client_allowed_scopes (
    client_id,
    scope_id
)
SELECT
    c.client_id,
    s.scope_id
FROM identity.oauth_clients c
CROSS JOIN identity.oauth_scopes s
WHERE
    (
        c.client_id = 'enterprise-web'
        AND s.scope_name IN (
            'profile:read',
            'profile:write',
            'orders:read'
        )
    )
    OR
    (
        c.client_id = 'internal-service'
        AND s.scope_name IN (
            'profile:read',
            'orders:read',
            'orders:write',
            'admin:write'
        )
    );

-- ============================================================================
-- SAMPLE CONSENT
-- ============================================================================

INSERT INTO identity.user_consents (
    user_id,
    client_id,
    scope_id,
    status,
    granted_at
)
SELECT
    u.user_id,
    'enterprise-web',
    s.scope_id,
    'GRANTED',
    CURRENT_TIMESTAMP
FROM identity.app_users u
JOIN identity.oauth_scopes s
    ON s.scope_name IN ('profile:read', 'orders:read')
WHERE u.email = 'employee@example.com';

-- ============================================================================
-- SAMPLE AUTHORIZATION CODES
-- ============================================================================

INSERT INTO identity.oauth_authorization_codes (
    code_hash,
    client_id,
    user_id,
    redirect_uri,
    state_hash,
    pkce_challenge,
    pkce_method,
    status,
    expires_at
)
SELECT
    repeat('a', 64),
    'enterprise-web',
    u.user_id,
    'https://portal.example.com/callback',
    repeat('b', 64),
    repeat('c', 43),
    'S256',
    'ISSUED',
    CURRENT_TIMESTAMP + INTERVAL '5 minutes'
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

-- A second record demonstrates an expired authorization request.
INSERT INTO identity.oauth_authorization_codes (
    code_hash,
    client_id,
    user_id,
    redirect_uri,
    state_hash,
    pkce_challenge,
    status,
    expires_at
)
SELECT
    repeat('d', 64),
    'enterprise-web',
    u.user_id,
    'https://portal.example.com/callback',
    repeat('e', 64),
    repeat('f', 43),
    'EXPIRED',
    CURRENT_TIMESTAMP - INTERVAL '1 hour'
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

-- ============================================================================
-- AUTHORIZATION CODE SCOPE ASSIGNMENT
-- ============================================================================

INSERT INTO identity.authorization_code_scopes (
    authorization_id,
    scope_id
)
SELECT
    ac.authorization_id,
    s.scope_id
FROM identity.oauth_authorization_codes ac
JOIN identity.oauth_scopes s
    ON s.scope_name IN ('profile:read', 'orders:read')
WHERE ac.code_hash = repeat('a', 64);

-- ============================================================================
-- SAMPLE REFRESH TOKEN FAMILY
-- ============================================================================

INSERT INTO identity.refresh_token_families (
    family_id,
    user_id,
    client_id
)
SELECT
    '11111111-1111-4111-8111-111111111111',
    u.user_id,
    'enterprise-web'
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

-- ============================================================================
-- SAMPLE REFRESH TOKENS
-- ============================================================================

INSERT INTO identity.refresh_tokens (
    token_hash,
    family_id,
    status,
    expires_at
)
VALUES
    (
        repeat('1', 64),
        '11111111-1111-4111-8111-111111111111',
        'ACTIVE',
        CURRENT_TIMESTAMP + INTERVAL '7 days'
    );

INSERT INTO identity.refresh_token_scopes (
    refresh_id,
    scope_id
)
SELECT
    rt.refresh_id,
    s.scope_id
FROM identity.refresh_tokens rt
JOIN identity.oauth_scopes s
    ON s.scope_name IN ('profile:read', 'orders:read')
WHERE rt.token_hash = repeat('1', 64);

-- ============================================================================
-- SAMPLE ACCESS TOKEN REGISTRATION
-- ============================================================================

INSERT INTO identity.access_tokens (
    token_hash,
    user_id,
    client_id,
    issuer,
    audience,
    expires_at
)
SELECT
    repeat('2', 64),
    u.user_id,
    'enterprise-web',
    'https://identity.example.com',
    'enterprise-web',
    CURRENT_TIMESTAMP + INTERVAL '15 minutes'
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

INSERT INTO identity.access_token_scopes (
    token_id,
    scope_id
)
SELECT
    at.token_id,
    s.scope_id
FROM identity.access_tokens at
JOIN identity.oauth_scopes s
    ON s.scope_name IN ('profile:read', 'orders:read')
WHERE at.token_hash = repeat('2', 64);

-- ============================================================================
-- SAMPLE AUDIT RECORDS
-- ============================================================================

INSERT INTO identity.security_audit_events (
    event_type,
    user_id,
    client_id,
    details
)
SELECT
    'LOGIN_SUCCESS',
    u.user_id,
    'enterprise-web',
    jsonb_build_object(
        'authentication_method', 'SOCIAL_LOGIN',
        'provider', 'GOOGLE'
    )
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

INSERT INTO identity.security_audit_events (
    event_type,
    user_id,
    client_id,
    details
)
SELECT
    'TOKEN_ISSUED',
    u.user_id,
    'enterprise-web',
    jsonb_build_object(
        'token_type', 'ACCESS',
        'lifetime_seconds', 900
    )
FROM identity.app_users u
WHERE u.email = 'employee@example.com';

-- ============================================================================
-- RETRIEVAL: REGISTERED CLIENTS AND REDIRECT URI
-- ============================================================================

SELECT
    c.client_id,
    c.client_name,
    c.client_type,
    r.redirect_uri,
    c.require_pkce,
    c.enabled
FROM identity.oauth_clients c
JOIN identity.oauth_redirect_uris r
    ON r.client_id = c.client_id
WHERE r.active = TRUE
ORDER BY c.client_id;

-- ============================================================================
-- VALIDATION: CLIENT SCOPE ELIGIBILITY
-- ============================================================================

SELECT
    c.client_id,
    s.scope_name,
    CASE
        WHEN c.enabled
         AND EXISTS (
             SELECT 1
             FROM identity.client_allowed_scopes cas
             WHERE cas.client_id = c.client_id
               AND cas.scope_id = s.scope_id
         )
        THEN 'PERMITTED'
        ELSE 'DENIED'
    END AS scope_decision
FROM identity.oauth_clients c
CROSS JOIN identity.oauth_scopes s
ORDER BY c.client_id, s.scope_name;

-- ============================================================================
-- VALIDATION: CONSENT STATUS
-- ============================================================================

SELECT
    email,
    client_name,
    scope_name,
    privileged,
    granted_at
FROM identity.active_user_consents
ORDER BY email, scope_name;

-- ============================================================================
-- VALIDATION: ACCESS TOKEN ELIGIBILITY
-- ============================================================================

SELECT
    token_hash,
    identity.is_access_token_eligible(
        token_hash,
        'enterprise-web',
        'profile:read'
    ) AS can_read_profile,
    identity.is_access_token_eligible(
        token_hash,
        'enterprise-web',
        'admin:write'
    ) AS can_perform_admin_write
FROM identity.access_tokens;

-- ============================================================================
-- AGGREGATION: TOKEN INVENTORY
-- ============================================================================

SELECT *
FROM identity.token_inventory
ORDER BY user_id, client_id;

-- ============================================================================
-- AGGREGATION: TOKEN STATUS
-- ============================================================================

SELECT
    status,
    COUNT(*) AS total_tokens,
    COUNT(*) FILTER (
        WHERE expires_at <= CURRENT_TIMESTAMP
    ) AS expired_by_time
FROM identity.access_tokens
GROUP BY status
ORDER BY status;

-- ============================================================================
-- REPORTING: SECURITY EVENTS
-- ============================================================================

SELECT
    event_type,
    COUNT(*) AS event_count,
    MIN(occurred_at) AS first_occurrence,
    MAX(occurred_at) AS latest_occurrence
FROM identity.security_audit_events
WHERE occurred_at >= CURRENT_TIMESTAMP - INTERVAL '30 days'
GROUP BY event_type
ORDER BY event_count DESC;

-- ============================================================================
-- WORKFLOW: CONSUME AUTHORIZATION CODE
-- ============================================================================
-- The transaction demonstrates single-use code processing.
-- In a production API, the application must validate PKCE before invoking
-- the final token issuance operation. This SQL function handles persistence
-- state, not cryptographic PKCE verification.

SAVEPOINT before_authorization_exchange;

SELECT *
FROM identity.consume_authorization_code(
    repeat('a', 64)::CHAR(64),
    'enterprise-web',
    'https://portal.example.com/callback'
);

-- The savepoint can be rolled back when the surrounding application detects
-- a failed cryptographic validation or downstream token issuance failure.
RELEASE SAVEPOINT before_authorization_exchange;

-- ============================================================================
-- WORKFLOW: DEMONSTRATE REFRESH TOKEN REPLAY DETECTION
-- ============================================================================
-- This operation intentionally attempts reuse of a revoked token.
-- It is isolated in a savepoint so the demonstration does not alter the
-- sample family's final state.

SAVEPOINT before_replay_test;

DO $$
DECLARE
    v_family UUID;
BEGIN
    SELECT family_id
    INTO v_family
    FROM identity.refresh_tokens
    WHERE token_hash = repeat('1', 64);

    UPDATE identity.refresh_tokens
    SET status = 'REVOKED',
        consumed_at = CURRENT_TIMESTAMP
    WHERE token_hash = repeat('1', 64);

    BEGIN
        PERFORM *
        FROM identity.rotate_refresh_token(
            repeat('1', 64)::CHAR(64),
            repeat('3', 64)::CHAR(64)
        );
    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Expected replay protection: %', SQLERRM;
    END;

    RAISE NOTICE 'Replay test family: %', v_family;
END;
$$;

ROLLBACK TO SAVEPOINT before_replay_test;

RELEASE SAVEPOINT before_replay_test;

-- ============================================================================
-- WORKFLOW: EXPIRE OLD AUTHORIZATION CODES
-- ============================================================================

UPDATE identity.oauth_authorization_codes
SET status = 'EXPIRED'
WHERE status = 'ISSUED'
  AND expires_at <= CURRENT_TIMESTAMP;

-- ============================================================================
-- WORKFLOW: REVOKE AN ACCESS TOKEN
-- ============================================================================

UPDATE identity.access_tokens
SET status = 'REVOKED',
    revoked_at = CURRENT_TIMESTAMP
WHERE token_hash = repeat('2', 64)
  AND status = 'ACTIVE';

INSERT INTO identity.security_audit_events (
    event_type,
    user_id,
    client_id,
    details
)
SELECT
    'TOKEN_REVOKED',
    user_id,
    client_id,
    jsonb_build_object('reason', 'ADMINISTRATIVE_REVOCATION')
FROM identity.access_tokens
WHERE token_hash = repeat('2', 64);

-- ============================================================================
-- ELIGIBILITY: USER, CLIENT, CONSENT AND SCOPE
-- ============================================================================

WITH requested_permissions AS (
    SELECT
        u.user_id,
        c.client_id,
        s.scope_id,
        s.scope_name
    FROM identity.app_users u
    CROSS JOIN identity.oauth_clients c
    CROSS JOIN identity.oauth_scopes s
    WHERE u.email = 'employee@example.com'
      AND c.client_id = 'enterprise-web'
      AND s.scope_name IN (
          'profile:read',
          'orders:read',
          'admin:write'
      )
),
eligibility AS (
    SELECT
        rp.user_id,
        rp.client_id,
        rp.scope_name,
        u.account_active,
        c.enabled,
        EXISTS (
            SELECT 1
            FROM identity.client_allowed_scopes cas
            WHERE cas.client_id = rp.client_id
              AND cas.scope_id = rp.scope_id
        ) AS client_scope_allowed,
        EXISTS (
            SELECT 1
            FROM identity.user_consents uc
            WHERE uc.user_id = rp.user_id
              AND uc.client_id = rp.client_id
              AND uc.scope_id = rp.scope_id
              AND uc.status = 'GRANTED'
        ) AS consent_granted
    FROM requested_permissions rp
    JOIN identity.app_users u
        ON u.user_id = rp.user_id
    JOIN identity.oauth_clients c
        ON c.client_id = rp.client_id
)
SELECT
    *,
    (
        account_active
        AND enabled
        AND client_scope_allowed
        AND consent_granted
    ) AS authorization_eligible
FROM eligibility
ORDER BY scope_name;

-- ============================================================================
-- ADMINISTRATIVE REPORT: REVOKED AND ACTIVE REFRESH FAMILIES
-- ============================================================================

SELECT
    rf.family_id,
    u.email,
    c.client_name,
    rf.revoked,
    COUNT(rt.refresh_id) AS total_refresh_tokens,
    COUNT(*) FILTER (
        WHERE rt.status = 'ACTIVE'
    ) AS active_refresh_tokens,
    COUNT(*) FILTER (
        WHERE rt.status = 'REVOKED'
    ) AS revoked_refresh_tokens
FROM identity.refresh_token_families rf
JOIN identity.app_users u
    ON u.user_id = rf.user_id
JOIN identity.oauth_clients c
    ON c.client_id = rf.client_id
LEFT JOIN identity.refresh_tokens rt
    ON rt.family_id = rf.family_id
GROUP BY
    rf.family_id,
    u.email,
    c.client_name,
    rf.revoked
ORDER BY u.email;

COMMIT;
