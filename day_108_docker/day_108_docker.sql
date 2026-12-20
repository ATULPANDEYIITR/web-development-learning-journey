/*
 * Day 108: Docker
 * PostgreSQL readiness assessment, evidence register and operational metric.
 *
 * Run:
 *   createdb web_learning
 *   psql -d web_learning -f day_108_docker.sql
 * The script is re-runnable and keeps this day's data in its own schema.
 */
BEGIN;

CREATE SCHEMA IF NOT EXISTS learning_day_108;
SET LOCAL search_path TO learning_day_108, public;

CREATE TABLE IF NOT EXISTS engineering_control (
    control_code VARCHAR(12) PRIMARY KEY,
    control_name TEXT NOT NULL,
    weight INTEGER NOT NULL CHECK (weight > 0),
    passed BOOLEAN NOT NULL,
    evidence TEXT NOT NULL,
    remediation TEXT NOT NULL,
    assessed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS operational_measurement (
    measurement_code VARCHAR(40) PRIMARY KEY,
    metric_name TEXT NOT NULL,
    numerator NUMERIC(14, 3) NOT NULL CHECK (numerator >= 0),
    denominator NUMERIC(14, 3) NOT NULL CHECK (denominator > 0),
    unit VARCHAR(40) NOT NULL,
    measured_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO engineering_control
    (control_code, control_name, weight, passed, evidence, remediation)
VALUES
    ('D01', 'A small, pinned base image is selected', 5, TRUE, 'The runtime image is version-pinned and excludes build tooling.', 'Pin a supported image digest or stable version and remove unnecessary packages.'),
    ('D02', 'The build uses reproducible dependency installation', 4, TRUE, 'Dependencies are locked and installed through the package manager.', 'Commit lock files and use deterministic install commands.'),
    ('D03', 'Build and runtime stages are separated', 4, TRUE, 'The final stage copies only compiled output and required runtime files.', 'Use a multi-stage Dockerfile and inspect the final image contents.'),
    ('D04', 'The process runs as a non-root user', 5, FALSE, 'The sample image still needs an explicit unprivileged runtime user.', 'Create a dedicated user and set USER before the application command.'),
    ('D05', 'Persistent data and configuration are externalized', 4, TRUE, 'Application state is stored outside the disposable container layer.', 'Mount a named volume for persistent data and inject configuration at runtime.'),
    ('D06', 'Health and resource boundaries are defined', 5, FALSE, 'A health check and memory/CPU policy are not yet enforced.', 'Add a meaningful HEALTHCHECK and set resource limits in deployment configuration.')
ON CONFLICT (control_code) DO UPDATE SET
    control_name = EXCLUDED.control_name,
    weight = EXCLUDED.weight,
    passed = EXCLUDED.passed,
    evidence = EXCLUDED.evidence,
    remediation = EXCLUDED.remediation,
    assessed_at = CURRENT_TIMESTAMP;

INSERT INTO operational_measurement
    (measurement_code, metric_name, numerator, denominator, unit)
VALUES
    ('primary_ratio', 'Image size budget usage', 420, 600, 'MB')
ON CONFLICT (measurement_code) DO UPDATE SET
    metric_name = EXCLUDED.metric_name,
    numerator = EXCLUDED.numerator,
    denominator = EXCLUDED.denominator,
    unit = EXCLUDED.unit,
    measured_at = CURRENT_TIMESTAMP;

CREATE INDEX IF NOT EXISTS idx_engineering_control_passed
    ON engineering_control (passed);

CREATE OR REPLACE VIEW readiness_summary AS
SELECT
    COUNT(*) AS total_controls,
    COUNT(*) FILTER (WHERE passed) AS passed_controls,
    COUNT(*) FILTER (WHERE NOT passed) AS open_controls,
    SUM(weight) AS total_weight,
    COALESCE(SUM(weight) FILTER (WHERE passed), 0) AS earned_weight,
    ROUND(100.0 * COALESCE(SUM(weight) FILTER (WHERE passed), 0)
          / NULLIF(SUM(weight), 0), 2) AS weighted_readiness_percent
FROM engineering_control;

-- Overall weighted readiness.
SELECT * FROM readiness_summary;

-- Remediation queue, highest-weight gaps first.
SELECT control_code, control_name, weight, evidence, remediation
FROM engineering_control
WHERE NOT passed
ORDER BY weight DESC, control_code;

-- Domain metric. Interpret the ratio in the context of its metric name and unit.
SELECT metric_name, numerator, denominator, unit,
       ROUND(100.0 * numerator / NULLIF(denominator, 0), 2) AS ratio_percent,
       measured_at
FROM operational_measurement;

DO $$
DECLARE
    control_count INTEGER;
    total_weight INTEGER;
BEGIN
    SELECT COUNT(*), COALESCE(SUM(weight), 0)
    INTO control_count, total_weight
    FROM engineering_control;

    IF control_count = 0 OR total_weight <= 0 THEN
        RAISE EXCEPTION 'Assessment must contain controls with positive total weight';
    END IF;

    RAISE NOTICE 'Day 108: stored % controls and % total weight',
        control_count, total_weight;
END;
$$;

COMMIT;
