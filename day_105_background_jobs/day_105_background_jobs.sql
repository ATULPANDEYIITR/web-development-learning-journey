/*
 * BACKGROUND JOB PROCESSING SYSTEM
 *
 * PostgreSQL 14+
 *
 * Features:
 * - Persistent job storage
 * - Job queues
 * - Scheduled execution
 * - Worker claiming
 * - Concurrent processing using SKIP LOCKED
 * - Retry handling
 * - Exponential backoff
 * - Dead-letter queue
 * - Job cancellation
 * - Execution history
 *
 * Workers claim jobs using claim_background_jobs().
 * Application workers execute registered job handlers.
 * The application must call complete_background_job()
 * or fail_background_job() after execution.
 */

BEGIN;

CREATE SCHEMA IF NOT EXISTS background_jobs;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TYPE background_jobs.job_status AS ENUM (
    'pending',
    'running',
    'retrying',
    'completed',
    'failed',
    'cancelled'
);

CREATE TABLE IF NOT EXISTS background_jobs.jobs (
    job_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    job_type VARCHAR(150) NOT NULL,

    payload JSONB NOT NULL DEFAULT '{}'::jsonb,

    priority SMALLINT NOT NULL DEFAULT 5,

    status background_jobs.job_status
        NOT NULL DEFAULT 'pending',

    attempts INTEGER NOT NULL DEFAULT 0,

    max_retries INTEGER NOT NULL DEFAULT 3,

    scheduled_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    started_at TIMESTAMPTZ,

    completed_at TIMESTAMPTZ,

    locked_by VARCHAR(150),

    locked_at TIMESTAMPTZ,

    last_error TEXT,

    result JSONB,

    CONSTRAINT valid_job_type
        CHECK (
            job_type ~ '^[a-zA-Z0-9_.-]{1,150}$'
        ),

    CONSTRAINT valid_priority
        CHECK (priority BETWEEN 1 AND 10),

    CONSTRAINT valid_attempts
        CHECK (attempts >= 0),

    CONSTRAINT valid_retries
        CHECK (max_retries >= 0),

    CONSTRAINT valid_payload
        CHECK (jsonb_typeof(payload) = 'object'),

    CONSTRAINT valid_result
        CHECK (
            result IS NULL OR
            jsonb_typeof(result) IN (
                'object',
                'array',
                'string',
                'number',
                'boolean',
                'null'
            )
        )
);

CREATE TABLE IF NOT EXISTS background_jobs.job_history (
    history_id BIGINT GENERATED ALWAYS AS IDENTITY
        PRIMARY KEY,

    job_id UUID NOT NULL
        REFERENCES background_jobs.jobs(job_id)
        ON DELETE CASCADE,

    previous_status background_jobs.job_status,

    new_status background_jobs.job_status NOT NULL,

    event_type VARCHAR(50) NOT NULL,

    details JSONB NOT NULL DEFAULT '{}'::jsonb,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_jobs_pending
ON background_jobs.jobs (
    scheduled_at,
    priority DESC,
    created_at
)
WHERE status IN ('pending', 'retrying');

CREATE INDEX IF NOT EXISTS idx_jobs_running
ON background_jobs.jobs (locked_at)
WHERE status = 'running';

CREATE INDEX IF NOT EXISTS idx_jobs_type
ON background_jobs.jobs (job_type);

CREATE INDEX IF NOT EXISTS idx_jobs_history
ON background_jobs.job_history (job_id, created_at DESC);


/*
 * Record all job state transitions.
 */

CREATE OR REPLACE FUNCTION background_jobs.record_job_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO background_jobs.job_history (
            job_id,
            previous_status,
            new_status,
            event_type,
            details
        )
        VALUES (
            NEW.job_id,
            NULL,
            NEW.status,
            'created',
            jsonb_build_object(
                'job_type', NEW.job_type
            )
        );

    ELSIF OLD.status IS DISTINCT FROM NEW.status THEN
        INSERT INTO background_jobs.job_history (
            job_id,
            previous_status,
            new_status,
            event_type,
            details
        )
        VALUES (
            NEW.job_id,
            OLD.status,
            NEW.status,
            'status_changed',
            jsonb_build_object(
                'attempts', NEW.attempts,
                'last_error', NEW.last_error
            )
        );
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_job_transition
ON background_jobs.jobs;

CREATE TRIGGER trg_job_transition
AFTER INSERT OR UPDATE OF status
ON background_jobs.jobs
FOR EACH ROW
EXECUTE FUNCTION background_jobs.record_job_transition();


/*
 * Submit a new background job.
 */

CREATE OR REPLACE FUNCTION background_jobs.submit_job(
    p_job_type TEXT,
    p_payload JSONB,
    p_priority SMALLINT DEFAULT 5,
    p_delay_seconds INTEGER DEFAULT 0,
    p_max_retries INTEGER DEFAULT 3
)
RETURNS UUID
LANGUAGE plpgsql
AS $$
DECLARE
    v_job_id UUID;
BEGIN
    IF p_job_type IS NULL OR
       p_job_type !~ '^[a-zA-Z0-9_.-]{1,150}$' THEN
        RAISE EXCEPTION 'Invalid job type.';
    END IF;

    IF p_payload IS NULL OR
       jsonb_typeof(p_payload) <> 'object' THEN
        RAISE EXCEPTION 'Payload must be a JSON object.';
    END IF;

    IF p_priority NOT BETWEEN 1 AND 10 THEN
        RAISE EXCEPTION 'Priority must be between 1 and 10.';
    END IF;

    IF p_delay_seconds < 0 OR p_max_retries < 0 THEN
        RAISE EXCEPTION 'Invalid scheduling or retry settings.';
    END IF;

    INSERT INTO background_jobs.jobs (
        job_type,
        payload,
        priority,
        scheduled_at,
        max_retries
    )
    VALUES (
        p_job_type,
        p_payload,
        p_priority,
        NOW() + make_interval(secs => p_delay_seconds),
        p_max_retries
    )
    RETURNING job_id INTO v_job_id;

    RETURN v_job_id;
END;
$$;


/*
 * Atomically claim available jobs.
 *
 * Multiple worker processes can execute this function
 * concurrently without claiming the same job.
 */

CREATE OR REPLACE FUNCTION background_jobs.claim_background_jobs(
    p_worker_id TEXT,
    p_batch_size INTEGER DEFAULT 1
)
RETURNS SETOF background_jobs.jobs
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_worker_id IS NULL OR
       p_worker_id !~ '^[a-zA-Z0-9_.-]{1,150}$' THEN
        RAISE EXCEPTION 'Invalid worker identifier.';
    END IF;

    IF p_batch_size NOT BETWEEN 1 AND 100 THEN
        RAISE EXCEPTION 'Batch size must be between 1 and 100.';
    END IF;

    RETURN QUERY
    WITH candidates AS (
        SELECT j.job_id
        FROM background_jobs.jobs AS j
        WHERE j.status IN ('pending', 'retrying')
          AND j.scheduled_at <= NOW()
        ORDER BY
            j.priority DESC,
            j.scheduled_at ASC,
            j.created_at ASC
        FOR UPDATE SKIP LOCKED
        LIMIT p_batch_size
    )
    UPDATE background_jobs.jobs AS j
    SET
        status = 'running',
        attempts = j.attempts + 1,
        started_at = NOW(),
        locked_by = p_worker_id,
        locked_at = NOW()
    FROM candidates AS c
    WHERE j.job_id = c.job_id
    RETURNING j.*;
END;
$$;


/*
 * Mark a successfully executed job as completed.
 */

CREATE OR REPLACE FUNCTION background_jobs.complete_background_job(
    p_job_id UUID,
    p_worker_id TEXT,
    p_result JSONB DEFAULT '{}'::jsonb
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF p_result IS NULL THEN
        RAISE EXCEPTION 'Result cannot be SQL NULL.';
    END IF;

    UPDATE background_jobs.jobs
    SET
        status = 'completed',
        result = p_result,
        completed_at = NOW(),
        locked_by = NULL,
        locked_at = NULL,
        last_error = NULL
    WHERE job_id = p_job_id
      AND status = 'running'
      AND locked_by = p_worker_id;

    GET DIAGNOSTICS v_count = ROW_COUNT;

    RETURN v_count = 1;
END;
$$;


/*
 * Retry failed jobs using exponential backoff.
 *
 * After the configured number of retries, the job
 * is permanently marked as failed.
 */

CREATE OR REPLACE FUNCTION background_jobs.fail_background_job(
    p_job_id UUID,
    p_worker_id TEXT,
    p_error TEXT,
    p_base_delay_seconds INTEGER DEFAULT 5
)
RETURNS background_jobs.job_status
LANGUAGE plpgsql
AS $$
DECLARE
    v_job background_jobs.jobs%ROWTYPE;
    v_delay_seconds BIGINT;
BEGIN
    IF p_error IS NULL OR length(p_error) = 0 THEN
        RAISE EXCEPTION 'Error message is required.';
    END IF;

    IF length(p_error) > 10000 THEN
        RAISE EXCEPTION 'Error message exceeds maximum length.';
    END IF;

    IF p_base_delay_seconds < 0 THEN
        RAISE EXCEPTION 'Retry delay cannot be negative.';
    END IF;

    SELECT *
    INTO v_job
    FROM background_jobs.jobs
    WHERE job_id = p_job_id
      AND status = 'running'
      AND locked_by = p_worker_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Job not found or not owned by worker.';
    END IF;

    IF v_job.attempts <= v_job.max_retries THEN

        v_delay_seconds :=
            LEAST(
                p_base_delay_seconds::BIGINT *
                power(2::NUMERIC, LEAST(v_job.attempts - 1, 20))::BIGINT,
                86400
            );

        UPDATE background_jobs.jobs
        SET
            status = 'retrying',
            scheduled_at = NOW() +
                make_interval(secs => v_delay_seconds::INTEGER),
            locked_by = NULL,
            locked_at = NULL,
            last_error = p_error
        WHERE job_id = p_job_id;

        RETURN 'retrying';

    ELSE

        UPDATE background_jobs.jobs
        SET
            status = 'failed',
            completed_at = NOW(),
            locked_by = NULL,
            locked_at = NULL,
            last_error = p_error
        WHERE job_id = p_job_id;

        RETURN 'failed';

    END IF;
END;
$$;


/*
 * Cancel a pending or retrying job.
 */

CREATE OR REPLACE FUNCTION background_jobs.cancel_background_job(
    p_job_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE background_jobs.jobs
    SET
        status = 'cancelled',
        completed_at = NOW(),
        locked_by = NULL,
        locked_at = NULL
    WHERE job_id = p_job_id
      AND status IN ('pending', 'retrying');

    GET DIAGNOSTICS v_count = ROW_COUNT;

    RETURN v_count = 1;
END;
$$;


/*
 * Recover jobs abandoned by workers.
 *
 * The timeout must exceed the maximum expected
 * execution time or be paired with worker heartbeats.
 */

CREATE OR REPLACE FUNCTION background_jobs.recover_abandoned_jobs(
    p_timeout_seconds INTEGER DEFAULT 300
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    IF p_timeout_seconds < 1 THEN
        RAISE EXCEPTION 'Timeout must be positive.';
    END IF;

    WITH abandoned AS (
        SELECT job_id
        FROM background_jobs.jobs
        WHERE status = 'running'
          AND locked_at < NOW() -
              make_interval(secs => p_timeout_seconds)
        FOR UPDATE SKIP LOCKED
    )
    UPDATE background_jobs.jobs AS j
    SET
        status = CASE
            WHEN j.attempts <= j.max_retries
                THEN 'retrying'::background_jobs.job_status
            ELSE 'failed'::background_jobs.job_status
        END,
        scheduled_at = CASE
            WHEN j.attempts <= j.max_retries
                THEN NOW() + INTERVAL '5 seconds'
            ELSE j.scheduled_at
        END,
        completed_at = CASE
            WHEN j.attempts > j.max_retries
                THEN NOW()
            ELSE NULL
        END,
        locked_by = NULL,
        locked_at = NULL,
        last_error = 'Worker lease expired.'
    FROM abandoned AS a
    WHERE j.job_id = a.job_id;

    GET DIAGNOSTICS v_count = ROW_COUNT;

    RETURN v_count;
END;
$$;


/*
 * Retrieve dead-letter jobs.
 */

CREATE OR REPLACE VIEW background_jobs.dead_letter_queue AS
SELECT
    job_id,
    job_type,
    payload,
    attempts,
    max_retries,
    last_error,
    created_at,
    completed_at
FROM background_jobs.jobs
WHERE status = 'failed';


/*
 * Job monitoring dashboard.
 */

CREATE OR REPLACE VIEW background_jobs.job_statistics AS
SELECT
    status,
    COUNT(*) AS total_jobs,
    AVG(attempts)::NUMERIC(10, 2) AS average_attempts
FROM background_jobs.jobs
GROUP BY status;


/*
 * Example scheduled jobs.
 */

DO $$
DECLARE
    v_email_id UUID;
    v_report_id UUID;
BEGIN
    v_email_id := background_jobs.submit_job(
        'email',
        '{"recipient":"user@example.com"}'::jsonb,
        8,
        0,
        3
    );

    v_report_id := background_jobs.submit_job(
        'report',
        '{"report_type":"daily"}'::jsonb,
        5,
        60,
        3
    );

    RAISE NOTICE 'Email job: %', v_email_id;
    RAISE NOTICE 'Report job: %', v_report_id;
END;
$$;

COMMIT;


/*
 * WORKER USAGE
 *
 * 1. Claim jobs:
 *
 * SELECT *
 * FROM background_jobs.claim_background_jobs(
 *     'worker-01',
 *     5
 * );
 *
 * 2. Execute the registered handler in the application.
 *
 * 3. On success:
 *
 * SELECT background_jobs.complete_background_job(
 *     'JOB_UUID',
 *     'worker-01',
 *     '{"delivered":true}'::jsonb
 * );
 *
 * 4. On failure:
 *
 * SELECT background_jobs.fail_background_job(
 *     'JOB_UUID',
 *     'worker-01',
 *     'Temporary service failure',
 *     5
 * );
 *
 * 5. Recover abandoned jobs:
 *
 * SELECT background_jobs.recover_abandoned_jobs(300);
 *
 * 6. Monitor:
 *
 * SELECT * FROM background_jobs.job_statistics;
 *
 * SELECT * FROM background_jobs.dead_letter_queue;
 *
 * SECURITY:
 * Grant application roles only the required EXECUTE
 * permissions on functions. Restrict direct table writes.
 * Use a dedicated worker identity and database credentials.
 */
