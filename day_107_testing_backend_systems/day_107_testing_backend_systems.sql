/*
 * Backend System Testing Framework
 *
 * PostgreSQL implementation of:
 * 1. Unit testing
 * 2. Integration testing
 * 3. API contract validation
 * 4. Database testing
 *
 * Requirements:
 * PostgreSQL 14+
 *
 * Execute:
 * psql -U postgres -d testing_db -f backend_testing.sql
 *
 * The script is self-contained and uses temporary test data.
 */

-- ============================================================
-- 1. SCHEMA
-- ============================================================

CREATE SCHEMA IF NOT EXISTS backend_testing;

SET search_path TO backend_testing, public;

CREATE TABLE IF NOT EXISTS users (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    name VARCHAR(150) NOT NULL,

    email VARCHAR(254) NOT NULL UNIQUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT users_name_not_empty
        CHECK (length(trim(name)) > 0),

    CONSTRAINT users_email_valid
        CHECK (
            email = lower(trim(email))
            AND email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        )
);

-- ============================================================
-- 2. APPLICATION FUNCTIONS
-- ============================================================

CREATE OR REPLACE FUNCTION create_user(
    p_name TEXT,
    p_email TEXT
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_id BIGINT;
    v_name TEXT;
    v_email TEXT;
BEGIN
    v_name := trim(p_name);
    v_email := lower(trim(p_email));

    IF v_name IS NULL OR v_name = '' THEN
        RAISE EXCEPTION 'Name cannot be empty'
            USING ERRCODE = '22023';
    END IF;

    IF v_email IS NULL OR
       v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
    THEN
        RAISE EXCEPTION 'Invalid email address'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO users(name, email)
    VALUES (v_name, v_email)
    RETURNING id INTO v_id;

    RETURN v_id;

EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'Email already exists'
            USING ERRCODE = '23505';
END;
$$;


CREATE OR REPLACE FUNCTION get_user(
    p_id BIGINT
)
RETURNS TABLE (
    user_id BIGINT,
    user_name VARCHAR(150),
    user_email VARCHAR(254)
)
LANGUAGE sql
STABLE
AS $$
    SELECT id, name, email
    FROM users
    WHERE id = p_id;
$$;


CREATE OR REPLACE FUNCTION delete_user(
    p_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted BOOLEAN;
BEGIN
    IF p_id IS NULL OR p_id <= 0 THEN
        RAISE EXCEPTION 'Invalid user ID'
            USING ERRCODE = '22023';
    END IF;

    DELETE FROM users
    WHERE id = p_id;

    v_deleted := FOUND;

    RETURN v_deleted;
END;
$$;


-- ============================================================
-- 3. API CONTRACT SIMULATION
-- ============================================================

CREATE OR REPLACE FUNCTION api_create_user(
    p_name TEXT,
    p_email TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_id BIGINT;
BEGIN
    v_id := create_user(p_name, p_email);

    RETURN jsonb_build_object(
        'status', 201,
        'message', 'User created',
        'data', (
            SELECT jsonb_build_object(
                'id', id,
                'name', name,
                'email', email
            )
            FROM users
            WHERE id = v_id
        )
    );

EXCEPTION
    WHEN unique_violation THEN
        RETURN jsonb_build_object(
            'status', 409,
            'error', 'Email already exists'
        );

    WHEN invalid_parameter_value THEN
        RETURN jsonb_build_object(
            'status', 400,
            'error', SQLERRM
        );

    WHEN OTHERS THEN
        RETURN jsonb_build_object(
            'status', 500,
            'error', 'Internal server error'
        );
END;
$$;


CREATE OR REPLACE FUNCTION api_get_user(
    p_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_user JSONB;
BEGIN
    IF p_id IS NULL OR p_id <= 0 THEN
        RETURN jsonb_build_object(
            'status', 400,
            'error', 'Invalid user ID'
        );
    END IF;

    SELECT jsonb_build_object(
        'id', id,
        'name', name,
        'email', email
    )
    INTO v_user
    FROM users
    WHERE id = p_id;

    IF v_user IS NULL THEN
        RETURN jsonb_build_object(
            'status', 404,
            'error', 'User not found'
        );
    END IF;

    RETURN jsonb_build_object(
        'status', 200,
        'data', v_user
    );
END;
$$;


-- ============================================================
-- 4. TEST RESULTS TABLE
-- ============================================================

CREATE TEMP TABLE test_results (
    test_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    test_category TEXT NOT NULL,
    test_name TEXT NOT NULL,
    test_status TEXT NOT NULL
        CHECK (test_status IN ('PASS', 'FAIL')),
    error_message TEXT,
    executed_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);


-- ============================================================
-- 5. UNIT TESTS
-- ============================================================

DO $$
DECLARE
    v_id BIGINT;
    v_user RECORD;
BEGIN

    -- Test user creation.
    BEGIN
        v_id := create_user(
            'Atul',
            'atul@example.com'
        );

        SELECT * INTO v_user
        FROM get_user(v_id);

        IF v_user.user_name <> 'Atul' THEN
            RAISE EXCEPTION 'Incorrect user name';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'UNIT',
            'Create user',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'UNIT',
            'Create user',
            'FAIL',
            SQLERRM
        );
    END;


    -- Test invalid name.
    BEGIN
        BEGIN
            PERFORM create_user('', 'invalid@example.com');

            RAISE EXCEPTION 'Empty name was accepted';

        EXCEPTION
            WHEN SQLSTATE '22023' THEN
                NULL;
        END;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'UNIT',
            'Reject empty name',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'UNIT',
            'Reject empty name',
            'FAIL',
            SQLERRM
        );
    END;


    -- Test invalid email.
    BEGIN
        BEGIN
            PERFORM create_user('Test', 'invalid-email');

            RAISE EXCEPTION 'Invalid email was accepted';

        EXCEPTION
            WHEN SQLSTATE '22023' THEN
                NULL;
        END;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'UNIT',
            'Reject invalid email',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'UNIT',
            'Reject invalid email',
            'FAIL',
            SQLERRM
        );
    END;


    -- Test duplicate email.
    BEGIN
        BEGIN
            PERFORM create_user(
                'Duplicate',
                'atul@example.com'
            );

            RAISE EXCEPTION 'Duplicate email accepted';

        EXCEPTION
            WHEN unique_violation THEN
                NULL;
        END;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'UNIT',
            'Reject duplicate email',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'UNIT',
            'Reject duplicate email',
            'FAIL',
            SQLERRM
        );
    END;

END;
$$;


-- ============================================================
-- 6. DATABASE TESTS
-- ============================================================

DO $$
DECLARE
    v_id BIGINT;
    v_count BIGINT;
BEGIN

    -- Verify parameterized record retrieval.
    BEGIN
        SELECT id INTO v_id
        FROM users
        WHERE email = 'atul@example.com';

        IF v_id IS NULL THEN
            RAISE EXCEPTION 'Record not found';
        END IF;

        INSERT INTO test_results VALUES (
            DEFAULT,
            'DATABASE',
            'Parameterized record retrieval',
            'PASS',
            NULL,
            CURRENT_TIMESTAMP
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'DATABASE',
            'Parameterized record retrieval',
            'FAIL',
            SQLERRM
        );
    END;


    -- Verify record count.
    BEGIN
        SELECT COUNT(*) INTO v_count
        FROM users;

        IF v_count < 1 THEN
            RAISE EXCEPTION 'Unexpected record count';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'DATABASE',
            'Record count',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'DATABASE',
            'Record count',
            'FAIL',
            SQLERRM
        );
    END;


    -- Verify unique constraint.
    BEGIN
        BEGIN
            INSERT INTO users(name, email)
            VALUES ('Duplicate', 'atul@example.com');

            RAISE EXCEPTION 'Unique constraint not enforced';

        EXCEPTION
            WHEN unique_violation THEN
                NULL;
        END;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'DATABASE',
            'Unique email constraint',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'DATABASE',
            'Unique email constraint',
            'FAIL',
            SQLERRM
        );
    END;

END;
$$;


-- ============================================================
-- 7. INTEGRATION TESTS
-- ============================================================

DO $$
DECLARE
    v_id BIGINT;
    v_user RECORD;
    v_deleted BOOLEAN;
BEGIN

    -- Complete create and retrieve workflow.
    BEGIN
        v_id := create_user(
            'Integration User',
            'integration@example.com'
        );

        SELECT * INTO v_user
        FROM get_user(v_id);

        IF v_user.user_email <> 'integration@example.com' THEN
            RAISE EXCEPTION 'Integration retrieval mismatch';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'INTEGRATION',
            'Create and retrieve workflow',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'INTEGRATION',
            'Create and retrieve workflow',
            'FAIL',
            SQLERRM
        );
    END;


    -- Complete create and delete workflow.
    BEGIN
        v_id := create_user(
            'Temporary User',
            'temporary@example.com'
        );

        v_deleted := delete_user(v_id);

        IF NOT v_deleted THEN
            RAISE EXCEPTION 'Deletion failed';
        END IF;

        IF EXISTS (
            SELECT 1 FROM users WHERE id = v_id
        ) THEN
            RAISE EXCEPTION 'Deleted user still exists';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'INTEGRATION',
            'Create and delete workflow',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'INTEGRATION',
            'Create and delete workflow',
            'FAIL',
            SQLERRM
        );
    END;

END;
$$;


-- ============================================================
-- 8. API CONTRACT TESTS
-- ============================================================

DO $$
DECLARE
    v_response JSONB;
    v_id BIGINT;
BEGIN

    -- Test successful API creation.
    BEGIN
        v_response := api_create_user(
            'API User',
            'api@example.com'
        );

        IF (v_response->>'status')::INTEGER <> 201 THEN
            RAISE EXCEPTION 'Expected API status 201';
        END IF;

        v_id := (v_response->'data'->>'id')::BIGINT;

        IF v_id IS NULL THEN
            RAISE EXCEPTION 'Missing user ID';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'API',
            'POST user creation',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'API',
            'POST user creation',
            'FAIL',
            SQLERRM
        );
    END;


    -- Test API retrieval.
    BEGIN
        v_response := api_get_user(1);

        IF (v_response->>'status')::INTEGER <> 200 THEN
            RAISE EXCEPTION 'Expected API status 200';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'API',
            'GET user retrieval',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'API',
            'GET user retrieval',
            'FAIL',
            SQLERRM
        );
    END;


    -- Test missing user.
    BEGIN
        v_response := api_get_user(999999);

        IF (v_response->>'status')::INTEGER <> 404 THEN
            RAISE EXCEPTION 'Expected API status 404';
        END IF;

        INSERT INTO test_results(
            test_category,
            test_name,
            test_status
        )
        VALUES (
            'API',
            'GET missing user',
            'PASS'
        );

    EXCEPTION WHEN OTHERS THEN
        INSERT INTO test_results(
            test_category,
            test_name,
            test_status,
            error_message
        )
        VALUES (
            'API',
            'GET missing user',
            'FAIL',
            SQLERRM
        );
    END;

END;
$$;


-- ============================================================
-- 9. TEST REPORT
-- ============================================================

SELECT
    test_category,
    test_name,
    test_status,
    error_message,
    executed_at
FROM test_results
ORDER BY test_id;


SELECT
    COUNT(*) AS total_tests,
    COUNT(*) FILTER (
        WHERE test_status = 'PASS'
    ) AS passed_tests,
    COUNT(*) FILTER (
        WHERE test_status = 'FAIL'
    ) AS failed_tests
FROM test_results;


-- ============================================================
-- 10. FAILURE STATUS
-- ============================================================

DO $$
DECLARE
    v_failures BIGINT;
BEGIN
    SELECT COUNT(*)
    INTO v_failures
    FROM test_results
    WHERE test_status = 'FAIL';

    IF v_failures > 0 THEN
        RAISE WARNING
            'Backend testing completed with % failures',
            v_failures;
    ELSE
        RAISE NOTICE
            'All backend tests passed successfully';
    END IF;
END;
$$;
