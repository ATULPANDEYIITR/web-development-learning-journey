/*
 * Day 112: Web Deployment. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_112_web_deployment.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_112;
SET LOCAL search_path TO learning_day_112,public;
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
('W01','Domain records point to the intended endpoint',5,TRUE,'The A/AAAA or CNAME records match the current deployment target.','Verify authoritative DNS answers and document record ownership.'),
('W02','HTTPS certificates are valid and renewed',5,TRUE,'The certificate chain and hostname are verified.','Automate issuance and renewal and alert on expiry.'),
('W03','HTTP redirects to HTTPS',4,TRUE,'Plain HTTP requests are redirected without exposing application data.','Use a permanent redirect after verifying the HTTPS endpoint.'),
('W04','The reverse proxy hides private upstream ports',5,TRUE,'Only the proxy is public; the app listens on a private interface.','Bind application ports privately and restrict firewall ingress.'),
('W05','Proxy limits and forwarding headers are configured',4,FALSE,'Request-size limits and trusted forwarding-header rules need review.','Set body-size and timeout limits and trust forwarded headers only from known proxies.'),
('W06','Deployment smoke tests verify user-visible routes',4,TRUE,'The homepage and health endpoint are checked after release.','Run an external HTTPS smoke test and verify expected status and headers.')
ON CONFLICT(control_code) DO UPDATE SET
 control_name=EXCLUDED.control_name,weight=EXCLUDED.weight,passed=EXCLUDED.passed,
 evidence=EXCLUDED.evidence,remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Deployment smoke checks passed',5,6,'checks')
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
 RAISE NOTICE 'Day 112: stored % controls with % total weight',n,w;
END $$;
COMMIT;
