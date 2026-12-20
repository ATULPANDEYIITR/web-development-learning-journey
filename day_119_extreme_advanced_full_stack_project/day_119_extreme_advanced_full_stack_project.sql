/*
 * Day 119: Extreme Advanced Full-Stack Project. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_119_extreme_advanced_full_stack_project.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_119;
SET LOCAL search_path TO learning_day_119,public;
CREATE TABLE IF NOT EXISTS engineering_control(
 control_code VARCHAR(12) PRIMARY KEY,control_name TEXT NOT NULL,
 weight INTEGER NOT NULL CHECK(weight>0),passed BOOLEAN NOT NULL,
 evidence TEXT NOT NULL,remediation TEXT NOT NULL,
 assessed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS operational_measurement(
 measurement_code VARCHAR(40) PRIMARY KEY,metric_name TEXT NOT NULL,
 numerator NUMERIC(14,3) NOT NULL CHECK(numerator>=0),
 denominator NUMERIC(14,3) NOT NULL CHECK(denominator>0),
 unit VARCHAR(40) NOT NULL,measured_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);
INSERT INTO engineering_control(control_code,control_name,weight,passed,evidence,remediation)
VALUES
('X01','Tenant identity is enforced at every data boundary',5,TRUE,'API queries are scoped to the authenticated tenant.','Derive tenant context from a verified identity and enforce it in repository queries.'),
('X02','Authentication and authorization are separate',5,TRUE,'Authentication establishes identity and RBAC checks permissions.','Centralize policy checks and deny by default.'),
('X03','Critical writes use transactions and constraints',5,TRUE,'Database constraints protect uniqueness and referential integrity.','Use transactions for multi-step writes and test concurrent requests.'),
('X04','Background work is idempotent and retry-safe',4,FALSE,'The queue retries jobs but duplicate execution is not yet fully protected.','Use idempotency keys, bounded retries and dead-letter handling.'),
('X05','Realtime events do not bypass authorization',5,TRUE,'Subscriptions verify tenant and resource access.','Authorize every subscription and avoid broadcasting private payloads.'),
('X06','The application has automated tests and deployment gates',5,FALSE,'Core tests exist, but production deployment still lacks a complete release gate.','Add integration tests, migration checks, image scanning and deployment smoke tests.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','SaaS acceptance tests completed',18,24,'tests')
ON CONFLICT(measurement_code) DO UPDATE SET metric_name=EXCLUDED.metric_name,
 numerator=EXCLUDED.numerator,denominator=EXCLUDED.denominator,unit=EXCLUDED.unit,
 measured_at=CURRENT_TIMESTAMP;
CREATE INDEX IF NOT EXISTS idx_engineering_control_passed ON engineering_control(passed);
CREATE OR REPLACE VIEW readiness_summary AS
SELECT COUNT(*) total_controls,COUNT(*) FILTER(WHERE passed) passed_controls,
 COUNT(*) FILTER(WHERE NOT passed) open_controls,SUM(weight) total_weight,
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
 RAISE NOTICE 'Day 119: stored % controls with % total weight',n,w;
END $$;
COMMIT;
