/*
 * Day 109: Docker Compose
 * PostgreSQL readiness assessment, evidence register and operational metric.
 *
 * Run:
 *   createdb web_learning
 *   psql -d web_learning -f day_109_docker_compose.sql
 * The script is re-runnable and keeps this day's data in its own schema.
 */
BEGIN;

CREATE SCHEMA IF NOT EXISTS learning_day_109;
SET LOCAL search_path TO learning_day_109, public;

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
    ('C01', 'Every service has an explicit image or build context', 5, TRUE, 'The web, API, database and cache services have reproducible definitions.', 'Pin images and keep build contexts small with a .dockerignore file.'),
    ('C02', 'Internal service communication uses service names', 4, TRUE, 'The API resolves the database by its Compose service name.', 'Avoid hard-coded container IP addresses.'),
    ('C03', 'Database data is stored in a named volume', 5, TRUE, 'Database files survive container recreation.', 'Use a named volume and test restore procedures.'),
    ('C04', 'Service health checks represent real readiness', 5, FALSE, 'The current health check confirms process existence but not application readiness.', 'Check a lightweight readiness endpoint or a database readiness command.'),
    ('C05', 'Startup dependencies use health conditions', 4, TRUE, 'The API waits for the database health condition before initialization.', 'Use depends_on with service_healthy where supported.'),
    ('C06', 'Only required ports are published to the host', 4, TRUE, 'The database is kept on the private Compose network.', 'Publish only user-facing ports and keep internal services private.')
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
    ('primary_ratio', 'Healthy services / declared services', 3, 4, 'services')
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

    RAISE NOTICE 'Day 109: stored % controls and % total weight',
        control_count, total_weight;
END;
$$;

COMMIT;
