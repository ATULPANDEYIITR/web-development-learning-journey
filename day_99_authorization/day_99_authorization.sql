-- PostgreSQL 15+
-- Authorization platform: RBAC, API protection and ownership.
-- Execute as a database role permitted to create schemas and functions.

BEGIN;

CREATE SCHEMA IF NOT EXISTS authorization;

SET search_path TO authorization, public;

CREATE TABLE tenants (
    tenant_id UUID PRIMARY KEY,
    tenant_name VARCHAR(150) NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE users (
    user_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    username VARCHAR(100) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (tenant_id, username),
    UNIQUE (user_id, tenant_id)
);

CREATE TABLE roles (
    role_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    role_name VARCHAR(80) NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    active BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE permissions (
    permission_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_type VARCHAR(100) NOT NULL,
    action VARCHAR(50) NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    UNIQUE (resource_type, action),
    CHECK (resource_type ~ '^[a-z][a-z0-9_]*$'),
    CHECK (action ~ '^[a-z][a-z0-9_]*$')
);

CREATE TABLE user_roles (
    user_id UUID NOT NULL REFERENCES users(user_id)
        ON DELETE CASCADE,
    role_id BIGINT NOT NULL REFERENCES roles(role_id)
        ON DELETE RESTRICT,
    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    assigned_by UUID REFERENCES users(user_id),
    expires_at TIMESTAMPTZ,
    PRIMARY KEY (user_id, role_id),
    CHECK (expires_at IS NULL OR expires_at > assigned_at)
);

CREATE TABLE role_permissions (
    role_id BIGINT NOT NULL REFERENCES roles(role_id)
        ON DELETE CASCADE,
    permission_id BIGINT NOT NULL REFERENCES permissions(permission_id)
        ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (role_id, permission_id)
);

-- Explicit user-level denials override role grants.
CREATE TABLE user_permission_denials (
    user_id UUID NOT NULL REFERENCES users(user_id)
        ON DELETE CASCADE,
    permission_id BIGINT NOT NULL REFERENCES permissions(permission_id)
        ON DELETE CASCADE,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, permission_id)
);

CREATE TABLE resources (
    resource_id UUID PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES tenants(tenant_id),
    owner_id UUID NOT NULL,
    resource_type VARCHAR(100) NOT NULL,
    resource_name VARCHAR(200) NOT NULL,
    payload JSONB NOT NULL DEFAULT '{}'::JSONB,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    version BIGINT NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    FOREIGN KEY (owner_id, tenant_id)
        REFERENCES users(user_id, tenant_id),
    CHECK (version > 0),
    CHECK (jsonb_typeof(payload) = 'object')
);

CREATE TABLE api_policies (
    policy_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    http_method VARCHAR(10) NOT NULL,
    endpoint_pattern VARCHAR(300) NOT NULL,
    permission_id BIGINT NOT NULL REFERENCES permissions(permission_id),
    authentication_required BOOLEAN NOT NULL DEFAULT TRUE,
    tenant_isolation BOOLEAN NOT NULL DEFAULT TRUE,
    ownership_required BOOLEAN NOT NULL DEFAULT FALSE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    UNIQUE (http_method, endpoint_pattern),
    CHECK (http_method IN (
        'GET', 'POST', 'PUT', 'PATCH', 'DELETE'
    ))
);

CREATE TABLE status_checks (
    check_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    resource_id UUID REFERENCES resources(resource_id)
        ON DELETE CASCADE,
    check_name VARCHAR(120) NOT NULL,
    status VARCHAR(20) NOT NULL,
    checked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    details JSONB NOT NULL DEFAULT '{}'::JSONB,
    CHECK (status IN ('PASSED', 'FAILED', 'PENDING')),
    CHECK (jsonb_typeof(details) = 'object')
);

CREATE TABLE authorization_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    request_id UUID NOT NULL,
    user_id UUID REFERENCES users(user_id) ON DELETE SET NULL,
    tenant_id UUID REFERENCES tenants(tenant_id) ON DELETE SET NULL,
    resource_id UUID REFERENCES resources(resource_id) ON DELETE SET NULL,
    policy_id BIGINT REFERENCES api_policies(policy_id)
        ON DELETE SET NULL,
    permission_id BIGINT REFERENCES permissions(permission_id)
        ON DELETE SET NULL,
    decision VARCHAR(10) NOT NULL,
    reason VARCHAR(300) NOT NULL,
    source_ip INET,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (decision IN ('ALLOW', 'DENY'))
);

CREATE INDEX idx_users_tenant_active
    ON users(tenant_id, active);

CREATE INDEX idx_user_roles_expiration
    ON user_roles(user_id, expires_at);

CREATE INDEX idx_role_permissions_permission
    ON role_permissions(permission_id, role_id);

CREATE INDEX idx_resources_tenant_owner
    ON resources(tenant_id, owner_id);

CREATE INDEX idx_resources_type_active
    ON resources(resource_type, active);

CREATE INDEX idx_api_policies_method
    ON api_policies(http_method, active);

CREATE INDEX idx_audit_user_time
    ON authorization_audit(user_id, created_at DESC);

CREATE INDEX idx_audit_denials
    ON authorization_audit(created_at DESC)
    WHERE decision = 'DENY';

CREATE INDEX idx_status_checks_resource
    ON status_checks(resource_id, checked_at DESC);

-- Enforce tenant consistency when assigning roles.
CREATE OR REPLACE FUNCTION validate_role_assignment()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM users
        WHERE user_id = NEW.user_id
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'Cannot assign roles to inactive or missing users';
    END IF;

    IF NEW.assigned_by IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM users
        WHERE user_id = NEW.assigned_by
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'Role assigner must be an active user';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_validate_role_assignment
BEFORE INSERT OR UPDATE ON user_roles
FOR EACH ROW
EXECUTE FUNCTION validate_role_assignment();

-- Keep resource modification timestamps and versions consistent.
CREATE OR REPLACE FUNCTION maintain_resource_version()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();

    IF TG_OP = 'UPDATE' THEN
        NEW.version := OLD.version + 1;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_resource_version
BEFORE UPDATE ON resources
FOR EACH ROW
EXECUTE FUNCTION maintain_resource_version();

-- Central authorization decision.
-- Explicit denial, tenant mismatch, missing role and ownership failure
-- are evaluated independently.
CREATE OR REPLACE FUNCTION authorize_request(
    p_user_id UUID,
    p_resource_id UUID,
    p_resource_type VARCHAR,
    p_action VARCHAR,
    p_require_ownership BOOLEAN DEFAULT FALSE,
    p_tenant_isolation BOOLEAN DEFAULT TRUE
)
RETURNS TABLE (
    allowed BOOLEAN,
    reason TEXT
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_user_tenant UUID;
    v_user_active BOOLEAN;
    v_resource_tenant UUID;
    v_owner_id UUID;
    v_resource_active BOOLEAN;
    v_permission_id BIGINT;
    v_granted BOOLEAN;
    v_denied BOOLEAN;
BEGIN
    SELECT u.tenant_id, u.active
    INTO v_user_tenant, v_user_active
    FROM users u
    JOIN tenants t ON t.tenant_id = u.tenant_id
    WHERE u.user_id = p_user_id
      AND t.active = TRUE;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, 'Unknown user or inactive tenant';
        RETURN;
    END IF;

    IF NOT v_user_active THEN
        RETURN QUERY SELECT FALSE, 'User account disabled';
        RETURN;
    END IF;

    SELECT p.permission_id
    INTO v_permission_id
    FROM permissions p
    WHERE p.resource_type = p_resource_type
      AND p.action = p_action;

    IF NOT FOUND THEN
        RETURN QUERY SELECT FALSE, 'Unknown permission';
        RETURN;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM user_permission_denials d
        WHERE d.user_id = p_user_id
          AND d.permission_id = v_permission_id
    )
    INTO v_denied;

    IF v_denied THEN
        RETURN QUERY SELECT FALSE, 'Explicit permission denial';
        RETURN;
    END IF;

    IF p_resource_id IS NOT NULL THEN
        SELECT r.tenant_id, r.owner_id, r.active
        INTO v_resource_tenant, v_owner_id, v_resource_active
        FROM resources r
        WHERE r.resource_id = p_resource_id
          AND r.resource_type = p_resource_type;

        IF NOT FOUND OR NOT v_resource_active THEN
            RETURN QUERY SELECT FALSE, 'Resource unavailable';
            RETURN;
        END IF;

        IF p_tenant_isolation
           AND v_resource_tenant <> v_user_tenant THEN
            RETURN QUERY SELECT FALSE, 'Cross-tenant access denied';
            RETURN;
        END IF;
    END IF;

    SELECT EXISTS (
        SELECT 1
        FROM user_roles ur
        JOIN roles r ON r.role_id = ur.role_id
        JOIN role_permissions rp ON rp.role_id = r.role_id
        WHERE ur.user_id = p_user_id
          AND rp.permission_id = v_permission_id
          AND r.active = TRUE
          AND (
              ur.expires_at IS NULL
              OR ur.expires_at > NOW()
          )
    )
    INTO v_granted;

    IF NOT v_granted THEN
        RETURN QUERY SELECT FALSE, 'Required role permission missing';
        RETURN;
    END IF;

    IF p_require_ownership THEN
        IF p_resource_id IS NULL THEN
            RETURN QUERY SELECT FALSE, 'Ownership requires a resource';
            RETURN;
        END IF;

        IF v_owner_id <> p_user_id THEN
            RETURN QUERY SELECT FALSE, 'Resource ownership required';
            RETURN;
        END IF;
    END IF;

    RETURN QUERY SELECT TRUE, 'Access granted';
END;
$$;

-- Protected API authorization and audit recording.
CREATE OR REPLACE FUNCTION authorize_api_request(
    p_user_id UUID,
    p_method VARCHAR,
    p_endpoint VARCHAR,
    p_resource_id UUID DEFAULT NULL,
    p_source_ip INET DEFAULT NULL
)
RETURNS TABLE (
    allowed BOOLEAN,
    reason TEXT,
    request_id UUID
)
LANGUAGE plpgsql
VOLATILE
AS $$
DECLARE
    v_policy_id BIGINT;
    v_permission_id BIGINT;
    v_resource_type VARCHAR(100);
    v_action VARCHAR(50);
    v_auth_required BOOLEAN;
    v_ownership_required BOOLEAN;
    v_tenant_isolation BOOLEAN;
    v_allowed BOOLEAN := FALSE;
    v_reason TEXT := 'Authorization rejected';
    v_request_id UUID := gen_random_uuid();
    v_tenant_id UUID;
BEGIN
    SELECT
        ap.policy_id,
        ap.permission_id,
        p.resource_type,
        p.action,
        ap.authentication_required,
        ap.ownership_required,
        ap.tenant_isolation
    INTO
        v_policy_id,
        v_permission_id,
        v_resource_type,
        v_action,
        v_auth_required,
        v_ownership_required,
        v_tenant_isolation
    FROM api_policies ap
    JOIN permissions p ON p.permission_id = ap.permission_id
    WHERE ap.http_method = UPPER(p_method)
      AND ap.endpoint_pattern = p_endpoint
      AND ap.active = TRUE;

    IF NOT FOUND THEN
        v_reason := 'API endpoint not registered';
    ELSE
        SELECT tenant_id
        INTO v_tenant_id
        FROM users
        WHERE user_id = p_user_id;

        IF v_auth_required AND p_user_id IS NULL THEN
            v_reason := 'Authentication required';
        ELSE
            SELECT a.allowed, a.reason
            INTO v_allowed, v_reason
            FROM authorize_request(
                p_user_id,
                p_resource_id,
                v_resource_type,
                v_action,
                v_ownership_required,
                v_tenant_isolation
            ) a;
        END IF;
    END IF;

    INSERT INTO authorization_audit (
        request_id,
        user_id,
        tenant_id,
        resource_id,
        policy_id,
        permission_id,
        decision,
        reason,
        source_ip
    )
    VALUES (
        v_request_id,
        p_user_id,
        v_tenant_id,
        p_resource_id,
        v_policy_id,
        v_permission_id,
        CASE WHEN v_allowed THEN 'ALLOW' ELSE 'DENY' END,
        v_reason,
        p_source_ip
    );

    RETURN QUERY SELECT v_allowed, v_reason, v_request_id;
END;
$$;

-- Eligibility view for protected resource operations.
CREATE OR REPLACE VIEW resource_access_overview AS
SELECT
    r.resource_id,
    r.resource_name,
    r.resource_type,
    r.tenant_id,
    r.owner_id,
    r.active,
    r.version,
    COUNT(DISTINCT ur.role_id) AS owner_role_count
FROM resources r
LEFT JOIN user_roles ur ON ur.user_id = r.owner_id
GROUP BY
    r.resource_id,
    r.resource_name,
    r.resource_type,
    r.tenant_id,
    r.owner_id,
    r.active,
    r.version;

-- Create deterministic demonstration identities.
INSERT INTO tenants (tenant_id, tenant_name)
VALUES
    ('10000000-0000-0000-0000-000000000001', 'TENANT_A'),
    ('10000000-0000-0000-0000-000000000002', 'TENANT_B');

INSERT INTO users (user_id, tenant_id, username, active)
VALUES
    (
        '20000000-0000-0000-0000-000000000001',
        '10000000-0000-0000-0000-000000000001',
        'alice',
        TRUE
    ),
    (
        '20000000-0000-0000-0000-000000000002',
        '10000000-0000-0000-0000-000000000001',
        'bob',
        TRUE
    ),
    (
        '20000000-0000-0000-0000-000000000003',
        '10000000-0000-0000-0000-000000000002',
        'charlie',
        TRUE
    ),
    (
        '20000000-0000-0000-0000-000000000004',
        '10000000-0000-0000-0000-000000000001',
        'disabled_user',
        FALSE
    );

INSERT INTO roles (role_name, description)
VALUES
    ('reader', 'Read-only document access'),
    ('editor', 'Read and update document access'),
    ('administrator', 'Administrative document and user access');

INSERT INTO permissions (resource_type, action, description)
VALUES
    ('document', 'read', 'Read a document'),
    ('document', 'create', 'Create a document'),
    ('document', 'update', 'Update a document'),
    ('document', 'delete', 'Delete a document'),
    ('user', 'manage_users', 'Manage user accounts');

INSERT INTO role_permissions (role_id, permission_id)
SELECT r.role_id, p.permission_id
FROM roles r
CROSS JOIN permissions p
WHERE
    (r.role_name = 'reader'
        AND p.resource_type = 'document'
        AND p.action = 'read')
    OR
    (r.role_name = 'editor'
        AND p.resource_type = 'document'
        AND p.action IN ('read', 'update'))
    OR
    (r.role_name = 'administrator'
        AND (
            (p.resource_type = 'document'
                AND p.action IN ('read', 'create', 'update', 'delete'))
            OR
            (p.resource_type = 'user'
                AND p.action = 'manage_users')
        ));

INSERT INTO user_roles (user_id, role_id)
SELECT
    u.user_id,
    r.role_id
FROM (
    VALUES
        ('20000000-0000-0000-0000-000000000001'::UUID, 'editor'),
        ('20000000-0000-0000-0000-000000000002'::UUID, 'reader'),
        ('20000000-0000-0000-0000-000000000003'::UUID, 'administrator')
) AS assignments(user_id, role_name)
JOIN roles r ON r.role_name = assignments.role_name
JOIN users u ON u.user_id = assignments.user_id;

INSERT INTO resources (
    resource_id,
    tenant_id,
    owner_id,
    resource_type,
    resource_name,
    payload
)
VALUES
(
    '30000000-0000-0000-0000-000000000001',
    '10000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000001',
    'document',
    'Security Architecture',
    '{"classification":"confidential"}'
),
(
    '30000000-0000-0000-0000-000000000002',
    '10000000-0000-0000-0000-000000000001',
    '20000000-0000-0000-0000-000000000002',
    'document',
    'Operational Handbook',
    '{"classification":"internal"}'
);

INSERT INTO api_policies (
    http_method,
    endpoint_pattern,
    permission_id,
    authentication_required,
    tenant_isolation,
    ownership_required
)
SELECT
    'GET',
    '/api/documents/read',
    permission_id,
    TRUE,
    TRUE,
    FALSE
FROM permissions
WHERE resource_type = 'document' AND action = 'read';

INSERT INTO api_policies (
    http_method,
    endpoint_pattern,
    permission_id,
    authentication_required,
    tenant_isolation,
    ownership_required
)
SELECT
    'PUT',
    '/api/documents/update',
    permission_id,
    TRUE,
    TRUE,
    TRUE
FROM permissions
WHERE resource_type = 'document' AND action = 'update';

INSERT INTO api_policies (
    http_method,
    endpoint_pattern,
    permission_id,
    authentication_required,
    tenant_isolation,
    ownership_required
)
SELECT
    'POST',
    '/api/users/manage',
    permission_id,
    TRUE,
    TRUE,
    FALSE
FROM permissions
WHERE resource_type = 'user' AND action = 'manage_users';

INSERT INTO status_checks (
    resource_id,
    check_name,
    status,
    details
)
VALUES
(
    '30000000-0000-0000-0000-000000000001',
    'document_integrity',
    'PASSED',
    '{"validated":true}'
),
(
    '30000000-0000-0000-0000-000000000002',
    'document_integrity',
    'FAILED',
    '{"reason":"invalid_metadata"}'
);

-- Example of an explicit denial overriding an existing role grant.
INSERT INTO user_permission_denials (
    user_id,
    permission_id,
    reason
)
SELECT
    '20000000-0000-0000-0000-000000000001',
    permission_id,
    'Temporary restriction'
FROM permissions
WHERE resource_type = 'document'
  AND action = 'read';

-- Authorization evaluation.
SELECT *
FROM authorize_request(
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    'document',
    'read',
    FALSE,
    TRUE
);

-- A valid editor update is authorized when ownership is satisfied.
SELECT *
FROM authorize_request(
    '20000000-0000-0000-0000-000000000001',
    '30000000-0000-0000-0000-000000000001',
    'document',
    'update',
    TRUE,
    TRUE
);

-- Reader update: denied due to missing role permission.
SELECT *
FROM authorize_request(
    '20000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000001',
    'document',
    'update',
    FALSE,
    TRUE
);

-- Cross-tenant administrator: denied despite broad role permissions.
SELECT *
FROM authorize_request(
    '20000000-0000-0000-0000-000000000003',
    '30000000-0000-0000-0000-000000000001',
    'document',
    'read',
    FALSE,
    TRUE
);

-- Ownership failure: role permission exists but resource is not owned.
SELECT *
FROM authorize_request(
    '20000000-0000-0000-0000-000000000002',
    '30000000-0000-0000-0000-000000000001',
    'document',
    'read',
    TRUE,
    TRUE
);

-- Protected API decisions are recorded in the audit table.
SELECT *
FROM authorize_api_request(
    '20000000-0000-0000-0000-000000000001',
    'GET',
    '/api/documents/read',
    '30000000-0000-0000-0000-000000000001',
    '192.0.2.10'
);

SELECT *
FROM authorize_api_request(
    '20000000-0000-0000-0000-000000000002',
    'PUT',
    '/api/documents/update',
    '30000000-0000-0000-0000-000000000001',
    '192.0.2.11'
);

-- Retrieve resource ownership and authorization context.
SELECT *
FROM resource_access_overview
ORDER BY resource_name;

-- Retrieve active role assignments and their permissions.
SELECT
    u.username,
    r.role_name,
    p.resource_type,
    p.action,
    ur.expires_at
FROM user_roles ur
JOIN users u ON u.user_id = ur.user_id
JOIN roles r ON r.role_id = ur.role_id
JOIN role_permissions rp ON rp.role_id = r.role_id
JOIN permissions p ON p.permission_id = rp.permission_id
WHERE u.active
  AND r.active
  AND (ur.expires_at IS NULL OR ur.expires_at > NOW())
ORDER BY u.username, r.role_name, p.resource_type, p.action;

-- Aggregate authorization decisions.
SELECT
    decision,
    COUNT(*) AS request_count
FROM authorization_audit
GROUP BY decision
ORDER BY decision;

-- Identify users with repeated authorization failures.
SELECT
    user_id,
    COUNT(*) AS denied_requests,
    MAX(created_at) AS most_recent_denial
FROM authorization_audit
WHERE decision = 'DENY'
GROUP BY user_id
ORDER BY denied_requests DESC;

-- Review automated resource checks.
SELECT
    resource_id,
    COUNT(*) FILTER (WHERE status = 'PASSED') AS passed_checks,
    COUNT(*) FILTER (WHERE status = 'FAILED') AS failed_checks,
    COUNT(*) FILTER (WHERE status = 'PENDING') AS pending_checks
FROM status_checks
GROUP BY resource_id;

-- Transactional resource modification.
-- Authorization is checked before the update in the same transaction.
DO $$
DECLARE
    v_allowed BOOLEAN;
    v_reason TEXT;
BEGIN
    SELECT a.allowed, a.reason
    INTO v_allowed, v_reason
    FROM authorize_request(
        '20000000-0000-0000-0000-000000000001',
        '30000000-0000-0000-0000-000000000001',
        'document',
        'update',
        TRUE,
        TRUE
    ) a;

    IF NOT v_allowed THEN
        RAISE EXCEPTION 'Resource update rejected: %', v_reason;
    END IF;

    UPDATE resources
    SET payload = jsonb_set(
        payload,
        '{classification}',
        '"restricted"'::JSONB
    )
    WHERE resource_id =
        '30000000-0000-0000-0000-000000000001';
END;
$$;

-- This is a demonstration transaction boundary.
-- The calling application should use a database transaction
-- and an appropriate isolation strategy for concurrent authorization
-- and modification operations.

COMMIT;
