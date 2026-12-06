-- ============================================================
-- RELATIONAL ORM DATABASE SYSTEM
-- PostgreSQL 15+
--
-- Demonstrates:
-- 1. Entity tables and ORM mappings
-- 2. Primary and foreign keys
-- 3. One-to-many relationships
-- 4. Many-to-many relationships
-- 5. Schema migrations
-- 6. Migration version tracking
-- 7. Optimistic locking
-- 8. ORM lifecycle and auditing
-- 9. Parameterized query patterns
-- 10. Repository reporting
-- 11. Referential integrity
-- 12. Transactional persistence
-- ============================================================

BEGIN;

-- ============================================================
-- 1. SCHEMA
-- ============================================================

DROP SCHEMA IF EXISTS orm_demo CASCADE;

CREATE SCHEMA orm_demo;

SET search_path TO orm_demo, public;

-- ============================================================
-- 2. ENUM TYPES
-- ============================================================

CREATE TYPE entity_state AS ENUM (
    'TRANSIENT',
    'MANAGED',
    'MODIFIED',
    'REMOVED',
    'DETACHED'
);

CREATE TYPE migration_status AS ENUM (
    'APPLIED',
    'FAILED'
);

CREATE TYPE relation_type AS ENUM (
    'ONE_TO_ONE',
    'ONE_TO_MANY',
    'MANY_TO_ONE',
    'MANY_TO_MANY'
);

-- ============================================================
-- 3. MIGRATION HISTORY
-- ============================================================

CREATE TABLE schema_migrations (
    version INTEGER PRIMARY KEY,
    description VARCHAR(250) NOT NULL,
    status migration_status NOT NULL DEFAULT 'APPLIED',
    checksum VARCHAR(128),
    applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_migration_version
        CHECK (version > 0)
);

INSERT INTO schema_migrations(version, description)
VALUES
    (1, 'Create core entity tables'),
    (2, 'Create relational association tables'),
    (3, 'Add optimistic locking and audit information');

-- ============================================================
-- 4. ENTITY METADATA
-- ============================================================

CREATE TABLE entity_metadata (
    entity_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    entity_name VARCHAR(100) NOT NULL UNIQUE,
    table_name VARCHAR(100) NOT NULL UNIQUE,
    primary_key_name VARCHAR(100) NOT NULL,
    description TEXT
);

INSERT INTO entity_metadata (
    entity_name,
    table_name,
    primary_key_name,
    description
)
VALUES
    ('User', 'users', 'id', 'Application user entity'),
    ('Post', 'posts', 'id', 'Published content entity'),
    ('Comment', 'comments', 'id', 'Post comment entity'),
    ('Tag', 'tags', 'id', 'Classification entity');

-- ============================================================
-- 5. USERS
-- ============================================================

CREATE TABLE users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    name VARCHAR(120) NOT NULL,

    email VARCHAR(255) NOT NULL UNIQUE,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    version INTEGER NOT NULL DEFAULT 1,

    CONSTRAINT users_name_length
        CHECK (char_length(trim(name)) >= 2),

    CONSTRAINT users_email_format
        CHECK (
            email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
        ),

    CONSTRAINT users_version_positive
        CHECK (version > 0)
);

CREATE INDEX idx_users_active
    ON users(active)
    WHERE active = TRUE;

-- ============================================================
-- 6. POSTS
-- ============================================================

CREATE TABLE posts (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    user_id BIGINT NOT NULL,

    title VARCHAR(200) NOT NULL,

    content TEXT NOT NULL,

    published BOOLEAN NOT NULL DEFAULT FALSE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    version INTEGER NOT NULL DEFAULT 1,

    CONSTRAINT posts_author_fk
        FOREIGN KEY(user_id)
        REFERENCES users(id)
        ON DELETE CASCADE,

    CONSTRAINT posts_title_nonempty
        CHECK (char_length(trim(title)) > 0),

    CONSTRAINT posts_version_positive
        CHECK (version > 0)
);

CREATE INDEX idx_posts_user_id
    ON posts(user_id);

CREATE INDEX idx_posts_created_at
    ON posts(created_at DESC);

CREATE INDEX idx_posts_published
    ON posts(published, created_at DESC);

-- ============================================================
-- 7. COMMENTS
-- ============================================================

CREATE TABLE comments (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    post_id BIGINT NOT NULL,

    body TEXT NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT comments_post_fk
        FOREIGN KEY(post_id)
        REFERENCES posts(id)
        ON DELETE CASCADE,

    CONSTRAINT comments_body_nonempty
        CHECK (char_length(trim(body)) > 0)
);

CREATE INDEX idx_comments_post_id
    ON comments(post_id);

-- ============================================================
-- 8. TAGS AND MANY-TO-MANY RELATIONSHIP
-- ============================================================

CREATE TABLE tags (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    name VARCHAR(80) NOT NULL UNIQUE,

    CONSTRAINT tags_name_nonempty
        CHECK (char_length(trim(name)) > 0)
);

CREATE TABLE post_tags (
    post_id BIGINT NOT NULL,

    tag_id BIGINT NOT NULL,

    PRIMARY KEY(post_id, tag_id),

    FOREIGN KEY(post_id)
        REFERENCES posts(id)
        ON DELETE CASCADE,

    FOREIGN KEY(tag_id)
        REFERENCES tags(id)
        ON DELETE CASCADE
);

CREATE INDEX idx_post_tags_tag_id
    ON post_tags(tag_id);

-- ============================================================
-- 9. RELATIONSHIP METADATA
-- ============================================================

CREATE TABLE entity_relations (
    relation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    source_entity VARCHAR(100) NOT NULL
        REFERENCES entity_metadata(entity_name),

    target_entity VARCHAR(100) NOT NULL
        REFERENCES entity_metadata(entity_name),

    relation_name VARCHAR(100) NOT NULL,

    relation_kind relation_type NOT NULL,

    foreign_key_name VARCHAR(100),

    UNIQUE(source_entity, relation_name)
);

INSERT INTO entity_relations (
    source_entity,
    target_entity,
    relation_name,
    relation_kind,
    foreign_key_name
)
VALUES
    ('User', 'Post', 'posts', 'ONE_TO_MANY', 'posts.user_id'),
    ('Post', 'User', 'author', 'MANY_TO_ONE', 'posts.user_id'),
    ('Post', 'Comment', 'comments', 'ONE_TO_MANY', 'comments.post_id'),
    ('Comment', 'Post', 'post', 'MANY_TO_ONE', 'comments.post_id'),
    ('Post', 'Tag', 'tags', 'MANY_TO_MANY', 'post_tags');

-- ============================================================
-- 10. ORM ENTITY STATE TRACKING
-- ============================================================

CREATE TABLE entity_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    entity_name VARCHAR(100) NOT NULL,

    entity_id BIGINT NOT NULL,

    previous_state entity_state,

    current_state entity_state NOT NULL,

    operation VARCHAR(30) NOT NULL,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_audit_operation
        CHECK (
            operation IN (
                'INSERT',
                'UPDATE',
                'DELETE',
                'DETACH'
            )
        )
);

CREATE INDEX idx_entity_audit_entity
    ON entity_audit(entity_name, entity_id, changed_at DESC);

-- ============================================================
-- 11. UPDATED_AT TRIGGER
-- ============================================================

CREATE OR REPLACE FUNCTION update_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER users_updated_at
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION update_timestamp();

CREATE TRIGGER posts_updated_at
BEFORE UPDATE ON posts
FOR EACH ROW
EXECUTE FUNCTION update_timestamp();

-- ============================================================
-- 12. OPTIMISTIC LOCKING
-- ============================================================

CREATE OR REPLACE FUNCTION enforce_version_increment()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.version <> OLD.version + 1 THEN
        RAISE EXCEPTION
            'Version conflict: expected version %',
            OLD.version + 1;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER users_version_guard
BEFORE UPDATE ON users
FOR EACH ROW
EXECUTE FUNCTION enforce_version_increment();

CREATE TRIGGER posts_version_guard
BEFORE UPDATE ON posts
FOR EACH ROW
EXECUTE FUNCTION enforce_version_increment();

-- ============================================================
-- 13. AUDIT TRIGGERS
-- ============================================================

CREATE OR REPLACE FUNCTION audit_entity_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    entity_id_value BIGINT;
    previous entity_state;
    current entity_state;
    action_name VARCHAR(30);
BEGIN
    IF TG_OP = 'INSERT' THEN
        entity_id_value := NEW.id;
        previous := NULL;
        current := 'MANAGED';
        action_name := 'INSERT';

    ELSIF TG_OP = 'UPDATE' THEN
        entity_id_value := NEW.id;
        previous := 'MANAGED';
        current := 'MODIFIED';
        action_name := 'UPDATE';

    ELSE
        entity_id_value := OLD.id;
        previous := 'MANAGED';
        current := 'REMOVED';
        action_name := 'DELETE';
    END IF;

    INSERT INTO entity_audit(
        entity_name,
        entity_id,
        previous_state,
        current_state,
        operation
    )
    VALUES (
        TG_TABLE_NAME,
        entity_id_value,
        previous,
        current,
        action_name
    );

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER audit_users
AFTER INSERT OR UPDATE OR DELETE ON users
FOR EACH ROW
EXECUTE FUNCTION audit_entity_change();

CREATE TRIGGER audit_posts
AFTER INSERT OR UPDATE OR DELETE ON posts
FOR EACH ROW
EXECUTE FUNCTION audit_entity_change();

-- ============================================================
-- 14. SAMPLE USERS
-- ============================================================

INSERT INTO users(name, email)
VALUES
    ('Atul Pandey', 'atul@example.com'),
    ('Rahul Sharma', 'rahul@example.com'),
    ('Priya Singh', 'priya@example.com'),
    ('Inactive User', 'inactive@example.com');

UPDATE users
SET active = FALSE
WHERE email = 'inactive@example.com';

-- ============================================================
-- 15. SAMPLE POSTS
-- ============================================================

INSERT INTO posts(user_id, title, content, published)
SELECT id,
       'Introduction to ORM',
       'Entity mapping, persistence contexts and relational models.',
       TRUE
FROM users
WHERE email = 'atul@example.com';

INSERT INTO posts(user_id, title, content, published)
SELECT id,
       'Database Migrations',
       'Version-controlled relational schema evolution.',
       TRUE
FROM users
WHERE email = 'atul@example.com';

INSERT INTO posts(user_id, title, content, published)
SELECT id,
       'ORM Relationships',
       'One-to-many and many-to-many mapping.',
       FALSE
FROM users
WHERE email = 'rahul@example.com';

-- ============================================================
-- 16. SAMPLE COMMENTS
-- ============================================================

INSERT INTO comments(post_id, body)
SELECT id, 'Useful explanation of entity relationships.'
FROM posts
WHERE title = 'Introduction to ORM';

INSERT INTO comments(post_id, body)
SELECT id, 'Migration history is important.'
FROM posts
WHERE title = 'Database Migrations';

-- ============================================================
-- 17. SAMPLE TAGS
-- ============================================================

INSERT INTO tags(name)
VALUES
    ('database'),
    ('orm'),
    ('postgresql'),
    ('architecture');

INSERT INTO post_tags(post_id, tag_id)
SELECT p.id, t.id
FROM posts p
CROSS JOIN tags t
WHERE
    (p.title = 'Introduction to ORM'
        AND t.name IN ('database', 'orm'))
    OR
    (p.title = 'Database Migrations'
        AND t.name IN ('database', 'postgresql'));

-- ============================================================
-- 18. ORM RELATIONSHIP VIEW
-- ============================================================

CREATE VIEW post_relationship_view AS
SELECT
    p.id AS post_id,
    p.title,
    p.published,
    u.id AS author_id,
    u.name AS author_name,
    COUNT(DISTINCT c.id) AS comment_count,
    COUNT(DISTINCT pt.tag_id) AS tag_count
FROM posts p
JOIN users u ON u.id = p.user_id
LEFT JOIN comments c ON c.post_id = p.id
LEFT JOIN post_tags pt ON pt.post_id = p.id
GROUP BY
    p.id,
    p.title,
    p.published,
    u.id,
    u.name;

-- ============================================================
-- 19. MIGRATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION register_migration(
    migration_version INTEGER,
    migration_description VARCHAR
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF migration_version <= 0 THEN
        RAISE EXCEPTION 'Migration version must be positive';
    END IF;

    INSERT INTO schema_migrations(
        version,
        description,
        status
    )
    VALUES (
        migration_version,
        migration_description,
        'APPLIED'
    );

EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION
            'Migration version % already exists',
            migration_version;
END;
$$;

-- ============================================================
-- 20. POST CREATION PROCEDURE
-- ============================================================

CREATE OR REPLACE PROCEDURE create_post(
    author_id BIGINT,
    post_title VARCHAR,
    post_content TEXT,
    OUT created_post_id BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF char_length(trim(post_title)) = 0 THEN
        RAISE EXCEPTION 'Post title cannot be empty';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM users
        WHERE id = author_id
          AND active = TRUE
    ) THEN
        RAISE EXCEPTION 'Author is missing or inactive';
    END IF;

    INSERT INTO posts(
        user_id,
        title,
        content
    )
    VALUES (
        author_id,
        post_title,
        post_content
    )
    RETURNING id INTO created_post_id;
END;
$$;

-- ============================================================
-- 21. ELIGIBILITY AND VALIDATION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION validate_post_for_publication(
    target_post_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    valid BOOLEAN;
BEGIN
    SELECT
        p.published = TRUE
        AND u.active = TRUE
        AND char_length(trim(p.title)) > 0
    INTO valid
    FROM posts p
    JOIN users u ON u.id = p.user_id
    WHERE p.id = target_post_id;

    RETURN COALESCE(valid, FALSE);
END;
$$;

-- ============================================================
-- 22. TRANSACTIONAL VERSIONED UPDATE
-- ============================================================

CREATE OR REPLACE FUNCTION update_post_title(
    target_post_id BIGINT,
    expected_version INTEGER,
    new_title VARCHAR
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    affected INTEGER;
BEGIN
    IF new_title IS NULL
       OR char_length(trim(new_title)) = 0
       OR char_length(new_title) > 200 THEN
        RAISE EXCEPTION 'Invalid post title';
    END IF;

    UPDATE posts
    SET
        title = new_title,
        version = version + 1
    WHERE id = target_post_id
      AND version = expected_version;

    GET DIAGNOSTICS affected = ROW_COUNT;

    IF affected = 0 THEN
        RAISE EXCEPTION
            'Post missing or optimistic locking conflict';
    END IF;
END;
$$;

-- ============================================================
-- 23. TRANSACTION DEMONSTRATION
-- ============================================================

SAVEPOINT before_temporary_insert;

INSERT INTO posts(user_id, title, content)
SELECT id,
       'Temporary Transaction',
       'This record will be rolled back.'
FROM users
WHERE email = 'atul@example.com';

ROLLBACK TO SAVEPOINT before_temporary_insert;

-- ============================================================
-- 24. QUERY: ENTITY RETRIEVAL
-- ============================================================

SELECT
    id,
    name,
    email,
    version
FROM users
ORDER BY id;

-- ============================================================
-- 25. QUERY: ONE-TO-MANY RELATIONSHIP
-- ============================================================

SELECT
    u.name,
    p.title
FROM users u
JOIN posts p ON p.user_id = u.id
ORDER BY u.id, p.id;

-- ============================================================
-- 26. QUERY: MANY-TO-MANY RELATIONSHIP
-- ============================================================

SELECT
    p.title,
    t.name AS tag_name
FROM posts p
JOIN post_tags pt ON pt.post_id = p.id
JOIN tags t ON t.id = pt.tag_id
ORDER BY p.id, t.name;

-- ============================================================
-- 27. QUERY: AGGREGATION
-- ============================================================

SELECT
    u.name,
    COUNT(DISTINCT p.id) AS total_posts,
    COUNT(DISTINCT c.id) AS total_comments
FROM users u
LEFT JOIN posts p ON p.user_id = u.id
LEFT JOIN comments c ON c.post_id = p.id
GROUP BY u.id, u.name
ORDER BY total_posts DESC;

-- ============================================================
-- 28. QUERY: COMMON TABLE EXPRESSION
-- ============================================================

WITH author_statistics AS (
    SELECT
        user_id,
        COUNT(*) AS post_count
    FROM posts
    GROUP BY user_id
)
SELECT
    u.name,
    COALESCE(s.post_count, 0) AS post_count
FROM users u
LEFT JOIN author_statistics s ON s.user_id = u.id
ORDER BY post_count DESC;

-- ============================================================
-- 29. QUERY: ORM ENTITY RELATIONSHIPS
-- ============================================================

SELECT *
FROM post_relationship_view
ORDER BY post_id;

-- ============================================================
-- 30. QUERY: MIGRATION HISTORY
-- ============================================================

SELECT
    version,
    description,
    status,
    applied_at
FROM schema_migrations
ORDER BY version;

-- ============================================================
-- 31. QUERY: AUDIT HISTORY
-- ============================================================

SELECT
    entity_name,
    entity_id,
    previous_state,
    current_state,
    operation,
    changed_at
FROM entity_audit
ORDER BY audit_id;

-- ============================================================
-- 32. QUERY: PUBLICATION ELIGIBILITY
-- ============================================================

SELECT
    p.id,
    p.title,
    validate_post_for_publication(p.id) AS eligible
FROM posts p
ORDER BY p.id;

-- ============================================================
-- 33. QUERY: SCHEMA METADATA
-- ============================================================

SELECT
    m.entity_name,
    m.table_name,
    m.primary_key_name,
    r.relation_name,
    r.target_entity,
    r.relation_kind
FROM entity_metadata m
LEFT JOIN entity_relations r
    ON r.source_entity = m.entity_name
ORDER BY m.entity_name, r.relation_name;

-- ============================================================
-- 34. QUERY: INVALID RELATIONSHIP DETECTION
-- ============================================================

SELECT
    p.id,
    p.user_id
FROM posts p
LEFT JOIN users u ON u.id = p.user_id
WHERE u.id IS NULL;

-- A valid database returns zero rows.

-- ============================================================
-- 35. PROCEDURE EXECUTION
-- ============================================================

DO $$
DECLARE
    author_id BIGINT;
    new_post_id BIGINT;
BEGIN
    SELECT id
    INTO author_id
    FROM users
    WHERE email = 'atul@example.com';

    CALL create_post(
        author_id,
        'Post Created Through Procedure',
        'Demonstration of database-side persistence.',
        new_post_id
    );

    RAISE NOTICE 'Created post ID: %', new_post_id;
END;
$$;

-- ============================================================
-- 36. INDEX AND CONSTRAINT INSPECTION
-- ============================================================

SELECT
    indexname,
    tablename,
    indexdef
FROM pg_indexes
WHERE schemaname = 'orm_demo'
ORDER BY tablename, indexname;

-- ============================================================
-- 37. FINAL DATA INTEGRITY CHECKS
-- ============================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM users WHERE email = 'atul@example.com'
    ) THEN
        RAISE EXCEPTION 'User insertion test failed';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM posts WHERE title = 'Introduction to ORM'
    ) THEN
        RAISE EXCEPTION 'Post insertion test failed';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM post_tags
    ) THEN
        RAISE EXCEPTION 'Many-to-many relationship test failed';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM entity_audit
    ) THEN
        RAISE EXCEPTION 'Audit trigger test failed';
    END IF;

    RAISE NOTICE 'ALL DATABASE INTEGRITY TESTS PASSED';
END;
$$;

COMMIT;
