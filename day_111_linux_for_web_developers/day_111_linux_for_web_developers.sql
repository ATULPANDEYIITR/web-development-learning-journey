/*
 * Day 111: Linux for Web Developers. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_111_linux_for_web_developers.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_111;
SET LOCAL search_path TO learning_day_111,public;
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
('L01','Application files have a dedicated owner and group',4,TRUE,'The service account owns only the files it needs.','Use a dedicated service user and avoid running applications as root.'),
('L02','Sensitive files use restrictive permissions',5,TRUE,'Environment and private key files are not readable by all users.','Apply least-privilege permissions such as 600 for private keys.'),
('L03','The service is supervised and restarts safely',5,TRUE,'The service manager tracks the application process.','Use systemd or an equivalent supervisor with restart limits.'),
('L04','Remote access uses key-based authentication',5,FALSE,'Password-based SSH access has not yet been disabled.','Install public keys, verify access, then disable password login where policy permits.'),
('L05','Logs are retained and searchable',4,TRUE,'Service logs include timestamps and can be queried by unit.','Use journald or centralized logging with a defined retention policy.'),
('L06','Open ports and running processes are reviewed',4,TRUE,'The host exposes only documented service ports.','Inspect listening sockets and disable unused services.')
ON CONFLICT(control_code) DO UPDATE SET
 control_name=EXCLUDED.control_name,weight=EXCLUDED.weight,passed=EXCLUDED.passed,
 evidence=EXCLUDED.evidence,remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Linux hardening controls passed',5,6,'controls')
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
 RAISE NOTICE 'Day 111: stored % controls with % total weight',n,w;
END $$;
COMMIT;
