/*
===========================================================
SECURE FILE UPLOAD SYSTEM
PostgreSQL 18 Compatible
===========================================================

Features:
1. Upload metadata management
2. Multipart upload session tracking
3. File validation records
4. Object storage metadata
5. SHA-256 integrity tracking
6. Upload lifecycle management
7. File ownership and access control
8. Expiration and cleanup support
9. Database constraints and indexes

The database stores metadata, not binary object contents.
Actual file bytes are stored in an object storage service.
*/

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS file_upload;

SET search_path TO file_upload, public;


/*
===========================================================
1. ENUM TYPES
===========================================================
*/

CREATE TYPE upload_status AS ENUM (
    'PENDING',
    'VALIDATING',
    'UPLOADING',
    'COMPLETED',
    'FAILED',
    'EXPIRED'
);

CREATE TYPE validation_status AS ENUM (
    'PENDING',
    'PASSED',
    'REJECTED'
);


/*
===========================================================
2. ALLOWED FILE TYPES
===========================================================
*/

CREATE TABLE allowed_file_types (

    extension VARCHAR(10) PRIMARY KEY,

    content_type VARCHAR(100) NOT NULL UNIQUE,

    max_file_size BIGINT NOT NULL,

    enabled BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_extension CHECK (
        extension IN ('.txt', '.pdf', '.png', '.jpg')
    ),

    CONSTRAINT positive_max_size CHECK (
        max_file_size > 0
    )
);


INSERT INTO allowed_file_types (
    extension,
    content_type,
    max_file_size
)
VALUES
    ('.txt', 'text/plain', 10485760),
    ('.pdf', 'application/pdf', 10485760),
    ('.png', 'image/png', 10485760),
    ('.jpg', 'image/jpeg', 10485760)
ON CONFLICT (extension)
DO UPDATE SET
    content_type = EXCLUDED.content_type,
    max_file_size = EXCLUDED.max_file_size;


/*
===========================================================
3. UPLOAD SESSIONS
===========================================================

One session represents one multipart upload operation.
The multipart HTTP parser and application service manage
the actual request and file bytes.
*/

CREATE TABLE upload_sessions (

    session_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    owner_id UUID NOT NULL,

    original_filename VARCHAR(255) NOT NULL,

    content_type VARCHAR(100) NOT NULL,

    expected_size BIGINT NOT NULL,

    expected_checksum CHAR(64),

    status upload_status NOT NULL DEFAULT 'PENDING',

    expires_at TIMESTAMPTZ NOT NULL DEFAULT (
        NOW() + INTERVAL '1 hour'
    ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    completed_at TIMESTAMPTZ,

    CONSTRAINT valid_filename CHECK (
        LENGTH(original_filename) BETWEEN 1 AND 255
        AND original_filename !~ '[/\\]'
        AND original_filename NOT IN ('.', '..')
    ),

    CONSTRAINT valid_expected_size CHECK (
        expected_size > 0
        AND expected_size <= 10485760
    ),

    CONSTRAINT valid_expected_checksum CHECK (
        expected_checksum IS NULL
        OR expected_checksum ~ '^[a-fA-F0-9]{64}$'
    ),

    CONSTRAINT valid_expiration CHECK (
        expires_at > created_at
    )
);


/*
===========================================================
4. UPLOAD PARTS
===========================================================

Supports multipart chunk uploads.
Each part has an independent checksum and size.
*/

CREATE TABLE upload_parts (

    part_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    session_id UUID NOT NULL REFERENCES upload_sessions(
        session_id
    ) ON DELETE CASCADE,

    part_number INTEGER NOT NULL,

    object_key VARCHAR(512) NOT NULL,

    part_size BIGINT NOT NULL,

    checksum CHAR(64) NOT NULL,

    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_part_number CHECK (
        part_number > 0
    ),

    CONSTRAINT valid_part_size CHECK (
        part_size > 0
        AND part_size <= 10485760
    ),

    CONSTRAINT valid_part_checksum CHECK (
        checksum ~ '^[a-fA-F0-9]{64}$'
    ),

    CONSTRAINT unique_session_part UNIQUE (
        session_id,
        part_number
    ),

    CONSTRAINT unique_part_object_key UNIQUE (
        object_key
    )
);


/*
===========================================================
5. FILE OBJECTS
===========================================================

Metadata for files successfully stored in object storage.
*/

CREATE TABLE uploaded_files (

    file_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    session_id UUID UNIQUE REFERENCES upload_sessions(
        session_id
    ) ON DELETE SET NULL,

    owner_id UUID NOT NULL,

    original_filename VARCHAR(255) NOT NULL,

    stored_filename VARCHAR(255) NOT NULL,

    object_key VARCHAR(512) NOT NULL UNIQUE,

    storage_provider VARCHAR(50) NOT NULL,

    storage_bucket VARCHAR(255) NOT NULL,

    content_type VARCHAR(100) NOT NULL,

    file_extension VARCHAR(10) NOT NULL REFERENCES
        allowed_file_types(extension),

    file_size BIGINT NOT NULL,

    sha256_checksum CHAR(64) NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    deleted_at TIMESTAMPTZ,

    CONSTRAINT valid_stored_filename CHECK (
        stored_filename ~ '^[a-f0-9-]+\.(txt|pdf|png|jpg)$'
    ),

    CONSTRAINT valid_object_key CHECK (
        object_key !~ '(^/|(^|/)\.\.(/|$))'
    ),

    CONSTRAINT valid_provider CHECK (
        storage_provider IN (
            'LOCAL',
            'S3',
            'AZURE',
            'GCS'
        )
    ),

    CONSTRAINT valid_file_size CHECK (
        file_size > 0
        AND file_size <= 10485760
    ),

    CONSTRAINT valid_checksum CHECK (
        sha256_checksum ~ '^[a-fA-F0-9]{64}$'
    ),

    CONSTRAINT valid_deleted_state CHECK (
        (is_active = TRUE AND deleted_at IS NULL)
        OR
        (is_active = FALSE AND deleted_at IS NOT NULL)
    )
);


/*
===========================================================
6. VALIDATION AUDIT
===========================================================
*/

CREATE TABLE upload_validation_logs (

    validation_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    session_id UUID REFERENCES upload_sessions(
        session_id
    ) ON DELETE SET NULL,

    file_id UUID REFERENCES uploaded_files(
        file_id
    ) ON DELETE SET NULL,

    validation_type VARCHAR(50) NOT NULL,

    validation_result validation_status NOT NULL,

    validation_message TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_validation_type CHECK (
        validation_type IN (
            'EXTENSION',
            'MIME_TYPE',
            'FILE_SIGNATURE',
            'FILE_SIZE',
            'CHECKSUM',
            'MALWARE_SCAN',
            'ACCESS_CONTROL'
        )
    )
);


/*
===========================================================
7. UPLOAD STATUS TRANSITIONS
===========================================================
*/

CREATE OR REPLACE FUNCTION validate_upload_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.status = 'PENDING'
            AND NEW.status IN ('VALIDATING', 'FAILED', 'EXPIRED'))

        OR

        (OLD.status = 'VALIDATING'
            AND NEW.status IN ('UPLOADING', 'FAILED', 'EXPIRED'))

        OR

        (OLD.status = 'UPLOADING'
            AND NEW.status IN ('COMPLETED', 'FAILED', 'EXPIRED'))

    ) THEN

        RAISE EXCEPTION
            'Invalid upload status transition: % -> %',
            OLD.status,
            NEW.status;

    END IF;

    IF NEW.status = 'COMPLETED' THEN
        NEW.completed_at = NOW();
    END IF;

    RETURN NEW;

END;
$$;


CREATE TRIGGER upload_status_transition_trigger

BEFORE UPDATE OF status ON upload_sessions

FOR EACH ROW

EXECUTE FUNCTION validate_upload_transition();


/*
===========================================================
8. VALIDATE FILE METADATA
===========================================================
*/

CREATE OR REPLACE FUNCTION validate_file_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE

    allowed_type allowed_file_types%ROWTYPE;

BEGIN

    SELECT *
    INTO allowed_type
    FROM allowed_file_types
    WHERE extension = NEW.file_extension
      AND enabled = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'File extension is disabled or invalid.';
    END IF;

    IF NEW.content_type <> allowed_type.content_type THEN
        RAISE EXCEPTION 'Content type mismatch.';
    END IF;

    IF NEW.file_size > allowed_type.max_file_size THEN
        RAISE EXCEPTION 'Maximum file size exceeded.';
    END IF;

    IF NEW.file_size <= 0 THEN
        RAISE EXCEPTION 'Empty files are not permitted.';
    END IF;

    IF NEW.original_filename ~ '[/\\]' THEN
        RAISE EXCEPTION 'Path separators are not permitted.';
    END IF;

    RETURN NEW;

END;
$$;


CREATE TRIGGER validate_uploaded_file_trigger

BEFORE INSERT OR UPDATE ON uploaded_files

FOR EACH ROW

EXECUTE FUNCTION validate_file_metadata();


/*
===========================================================
9. RECORD VALIDATION RESULT
===========================================================
*/

CREATE OR REPLACE FUNCTION record_validation(
    p_session_id UUID,
    p_validation_type VARCHAR(50),
    p_result validation_status,
    p_message TEXT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE

    result_id BIGINT;

BEGIN

    IF p_session_id IS NULL THEN
        RAISE EXCEPTION 'Session ID is required.';
    END IF;

    INSERT INTO upload_validation_logs (
        session_id,
        validation_type,
        validation_result,
        validation_message
    )
    VALUES (
        p_session_id,
        p_validation_type,
        p_result,
        p_message
    )
    RETURNING validation_id INTO result_id;

    RETURN result_id;

END;
$$;


/*
===========================================================
10. COMPLETE UPLOAD
===========================================================

The application must first verify that the object exists
and that its checksum matches the expected checksum.
*/

CREATE OR REPLACE FUNCTION complete_upload(
    p_session_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE

    current_session upload_sessions%ROWTYPE;

    total_size BIGINT;

BEGIN

    SELECT *
    INTO current_session
    FROM upload_sessions
    WHERE session_id = p_session_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Upload session not found.';
    END IF;

    IF current_session.status <> 'UPLOADING' THEN
        RAISE EXCEPTION 'Session is not ready for completion.';
    END IF;

    IF current_session.expires_at <= NOW() THEN
        RAISE EXCEPTION 'Upload session has expired.';
    END IF;

    SELECT COALESCE(SUM(part_size), 0)
    INTO total_size
    FROM upload_parts
    WHERE session_id = p_session_id;

    IF total_size <> current_session.expected_size THEN
        RAISE EXCEPTION 'Uploaded parts do not match expected size.';
    END IF;

    UPDATE upload_sessions
    SET status = 'COMPLETED'
    WHERE session_id = p_session_id;

    RETURN TRUE;

END;
$$;


/*
===========================================================
11. SOFT DELETE
===========================================================
*/

CREATE OR REPLACE FUNCTION soft_delete_file(
    p_file_id UUID,
    p_owner_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE

    affected INTEGER;

BEGIN

    UPDATE uploaded_files

    SET
        is_active = FALSE,
        deleted_at = NOW()

    WHERE
        file_id = p_file_id
        AND owner_id = p_owner_id
        AND is_active = TRUE;

    GET DIAGNOSTICS affected = ROW_COUNT;

    RETURN affected = 1;

END;
$$;


/*
===========================================================
12. INDEXES
===========================================================
*/

CREATE INDEX idx_upload_owner
ON upload_sessions(owner_id);

CREATE INDEX idx_upload_status
ON upload_sessions(status);

CREATE INDEX idx_upload_expiration
ON upload_sessions(expires_at);

CREATE INDEX idx_parts_session
ON upload_parts(session_id, part_number);

CREATE INDEX idx_files_owner_active
ON uploaded_files(owner_id, uploaded_at DESC)
WHERE is_active = TRUE;

CREATE INDEX idx_files_checksum
ON uploaded_files(sha256_checksum);

CREATE INDEX idx_validation_session
ON upload_validation_logs(session_id, created_at DESC);


/*
===========================================================
13. FILE METADATA VIEW
===========================================================
*/

CREATE OR REPLACE VIEW active_uploaded_files AS

SELECT

    file_id,
    owner_id,
    original_filename,
    stored_filename,
    object_key,
    storage_provider,
    storage_bucket,
    content_type,
    file_extension,
    file_size,
    sha256_checksum,
    uploaded_at

FROM uploaded_files

WHERE is_active = TRUE;


/*
===========================================================
14. EXPIRED SESSION CLEANUP
===========================================================
*/

CREATE OR REPLACE FUNCTION expire_upload_sessions()
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE

    affected BIGINT;

BEGIN

    UPDATE upload_sessions

    SET status = 'EXPIRED'

    WHERE
        status IN ('PENDING', 'VALIDATING', 'UPLOADING')
        AND expires_at <= NOW();

    GET DIAGNOSTICS affected = ROW_COUNT;

    RETURN affected;

END;
$$;


/*
===========================================================
15. ACCESS CONTROL
===========================================================

The application must create and configure database roles.
The owner UUID must be obtained from authenticated identity,
not accepted as an unrestricted client-supplied value.

RLS is enabled as defense in depth.
*/

ALTER TABLE upload_sessions ENABLE ROW LEVEL SECURITY;

ALTER TABLE uploaded_files ENABLE ROW LEVEL SECURITY;

ALTER TABLE upload_parts ENABLE ROW LEVEL SECURITY;

ALTER TABLE upload_validation_logs ENABLE ROW LEVEL SECURITY;


CREATE POLICY upload_sessions_owner_policy

ON upload_sessions

USING (
    owner_id = NULLIF(
        current_setting('app.user_id', TRUE),
        ''
    )::UUID
)

WITH CHECK (
    owner_id = NULLIF(
        current_setting('app.user_id', TRUE),
        ''
    )::UUID
);


CREATE POLICY uploaded_files_owner_policy

ON uploaded_files

USING (
    owner_id = NULLIF(
        current_setting('app.user_id', TRUE),
        ''
    )::UUID
)

WITH CHECK (
    owner_id = NULLIF(
        current_setting('app.user_id', TRUE),
        ''
    )::UUID
);


CREATE POLICY upload_parts_owner_policy

ON upload_parts

USING (
    EXISTS (
        SELECT 1
        FROM upload_sessions s
        WHERE s.session_id = upload_parts.session_id
        AND s.owner_id = NULLIF(
            current_setting('app.user_id', TRUE),
            ''
        )::UUID
    )
)

WITH CHECK (
    EXISTS (
        SELECT 1
        FROM upload_sessions s
        WHERE s.session_id = upload_parts.session_id
        AND s.owner_id = NULLIF(
            current_setting('app.user_id', TRUE),
            ''
        )::UUID
    )
);


CREATE POLICY validation_owner_policy

ON upload_validation_logs

USING (
    EXISTS (
        SELECT 1
        FROM upload_sessions s
        WHERE s.session_id = upload_validation_logs.session_id
        AND s.owner_id = NULLIF(
            current_setting('app.user_id', TRUE),
            ''
        )::UUID
    )
);


/*
===========================================================
16. VERIFICATION QUERIES
===========================================================
*/

SELECT
    extension,
    content_type,
    max_file_size,
    enabled
FROM allowed_file_types
ORDER BY extension;

SELECT
    COUNT(*) AS total_uploads,
    COUNT(*) FILTER (
        WHERE status = 'COMPLETED'
    ) AS completed_uploads,
    COUNT(*) FILTER (
        WHERE status = 'FAILED'
    ) AS failed_uploads,
    COUNT(*) FILTER (
        WHERE status = 'EXPIRED'
    ) AS expired_uploads
FROM upload_sessions;

COMMIT;
