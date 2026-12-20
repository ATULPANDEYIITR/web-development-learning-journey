/*
 * Day 110: CI/CD. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_110_ci_cd.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_110;
SET LOCAL search_path TO learning_day_110,public;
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
('P01','Pull requests trigger automated validation',5,TRUE,'The workflow runs on pull requests and pushes to the primary branch.','Define explicit pull_request and push triggers.'),
('P02','Formatting, linting and tests run before packaging',5,TRUE,'Quality gates execute before the artifact is published.','Fail the pipeline when lint or tests fail.'),
('P03','Build artifacts are immutable and traceable',4,TRUE,'The artifact records the source commit and build identifier.','Attach commit SHA, version and checksum metadata.'),
('P04','Workflow permissions follow least privilege',5,FALSE,'The sample workflow still grants broader token access than the job needs.','Set contents: read by default and grant deploy permissions only to the deploy job.'),
('P05','Deployment uses protected environments',5,TRUE,'Production deployment is associated with an approval-controlled environment.','Configure environment reviewers and deployment branch restrictions.'),
('P06','Failure and rollback paths are documented',4,FALSE,'A failed deployment is detected, but rollback is still a manual undocumented step.','Add health verification and a tested rollback command or workflow.')
ON CONFLICT(control_code) DO UPDATE SET
 control_name=EXCLUDED.control_name,weight=EXCLUDED.weight,passed=EXCLUDED.passed,
 evidence=EXCLUDED.evidence,remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Successful required pipeline stages',4,6,'stages')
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
 RAISE NOTICE 'Day 110: stored % controls with % total weight',n,w;
END $$;
COMMIT;
