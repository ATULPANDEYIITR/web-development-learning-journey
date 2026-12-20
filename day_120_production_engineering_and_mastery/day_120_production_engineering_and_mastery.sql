/*
 * Day 120: Production Engineering & Mastery. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_120_production_engineering_and_mastery.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_120;
SET LOCAL search_path TO learning_day_120,public;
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
('M01','Architecture and dependencies are documented',4,TRUE,'The system diagram and important design decisions are available.','Record component owners, data flows and critical dependencies.'),
('M02','Security review covers application and infrastructure',5,TRUE,'Authentication, authorization, secrets, dependencies and ingress are reviewed.','Track findings with severity, owner and remediation evidence.'),
('M03','Performance and capacity targets are verified',5,TRUE,'Representative load and user-experience tests have results.','Retain test configuration, workload profile and measured limits.'),
('M04','Backups have been restored in a test exercise',5,FALSE,'Backups exist, but a full restore has not been measured.','Restore into an isolated environment and record recovery time and data loss.'),
('M05','Incident runbooks and alert ownership are clear',4,TRUE,'Critical alerts have a named owner and response steps.','Practice one incident scenario and update the runbook.'),
('M06','Release and portfolio evidence is reproducible',4,FALSE,'The project is documented, but a clean-clone release walkthrough is incomplete.','Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Production readiness controls verified',10,12,'controls')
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
 RAISE NOTICE 'Day 120: stored % controls with % total weight',n,w;
END $$;
COMMIT;
