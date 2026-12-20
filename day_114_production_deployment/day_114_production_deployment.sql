/*
 * Day 114: Production Deployment. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_114_production_deployment.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_114;
SET LOCAL search_path TO learning_day_114,public;
CREATE TABLE IF NOT EXISTS engineering_control(
 control_code VARCHAR(12) PRIMARY KEY,
 control_name TEXT NOT NULL,
 weight INTEGER NOT NULL CHECK(weight>0),
 passed BOOLEAN NOT NULL,
 evidence TEXT NOT NULL,
 remediation TEXT NOT NULL,
 assessed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS operational_measurement(
 measurement_code VARCHAR(40) PRIMARY KEY,
 metric_name TEXT NOT NULL,
 numerator NUMERIC(14,3) NOT NULL CHECK(numerator>=0),
 denominator NUMERIC(14,3) NOT NULL CHECK(denominator>0),
 unit VARCHAR(40) NOT NULL,
 measured_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO engineering_control(control_code,control_name,weight,passed,evidence,remediation)
VALUES
('R01','The production artifact is the tested build',5,TRUE,'The promoted artifact is created once and identified by its source commit.','Promote the same immutable artifact through staging and production.'),
('R02','Environment configuration is external to the image',5,TRUE,'Environment-specific values are injected at deployment time.','Keep secrets outside images, repositories and build logs.'),
('R03','Readiness checks pass before traffic is shifted',5,TRUE,'The new version passes health and dependency checks.','Check application readiness, database access and critical dependencies.'),
('R04','Traffic rollout has measurable stop conditions',5,FALSE,'The canary rollout has no explicit error-rate or latency threshold.','Define thresholds and automatically pause or roll back when they are exceeded.'),
('R05','Database migrations support safe deployment order',4,TRUE,'The schema change is designed for backward-compatible rollout.','Use expand-and-contract migrations and verify rollback limitations.'),
('R06','Rollback procedure is tested',5,FALSE,'The previous application artifact is available but rollback has not been rehearsed.','Run a rollback exercise and document data migration recovery steps.')
ON CONFLICT(control_code) DO UPDATE SET
 control_name=EXCLUDED.control_name,weight=EXCLUDED.weight,passed=EXCLUDED.passed,
 evidence=EXCLUDED.evidence,remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Healthy canary requests',998,1000,'requests')
ON CONFLICT(measurement_code) DO UPDATE SET
 metric_name=EXCLUDED.metric_name,numerator=EXCLUDED.numerator,
 denominator=EXCLUDED.denominator,unit=EXCLUDED.unit,measured_at=CURRENT_TIMESTAMP;
CREATE INDEX IF NOT EXISTS idx_engineering_control_passed ON engineering_control(passed);
CREATE OR REPLACE VIEW readiness_summary AS
SELECT COUNT(*) total_controls,
 COUNT(*) FILTER(WHERE passed) passed_controls,
 COUNT(*) FILTER(WHERE NOT passed) open_controls,
 SUM(weight) total_weight,
 COALESCE(SUM(weight) FILTER(WHERE passed),0) earned_weight,
 ROUND(100.0*COALESCE(SUM(weight) FILTER(WHERE passed),0)/NULLIF(SUM(weight),0),2) readiness_percent
FROM engineering_control;
SELECT * FROM readiness_summary;
SELECT control_code,control_name,weight,evidence,remediation
FROM engineering_control WHERE NOT passed ORDER BY weight DESC,control_code;
SELECT metric_name,numerator,denominator,unit,
 ROUND(100.0*numerator/NULLIF(denominator,0),2) ratio_percent
FROM operational_measurement;
DO $$
DECLARE n INTEGER; w INTEGER;
BEGIN
 SELECT COUNT(*),COALESCE(SUM(weight),0) INTO n,w FROM engineering_control;
 IF n=0 OR w<=0 THEN RAISE EXCEPTION 'Assessment has no valid controls'; END IF;
 RAISE NOTICE 'Day 114: stored % controls with % total weight',n,w;
END $$;
COMMIT;
