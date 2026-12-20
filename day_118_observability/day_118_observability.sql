/*
 * Day 118: Observability. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_118_observability.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_118;
SET LOCAL search_path TO learning_day_118,public;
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
('O01','Application logs are structured and useful',4,TRUE,'Logs include timestamp, severity, service and correlation identifiers.','Use structured JSON and avoid secrets or unnecessary personal data.'),
('O02','Service metrics cover traffic, errors and latency',5,TRUE,'Request rate, error rate and latency distributions are measured.','Use histograms for latency and bounded-cardinality labels.'),
('O03','Traces connect cross-service requests',5,TRUE,'Trace context is propagated across service boundaries.','Instrument inbound and outbound operations using OpenTelemetry.'),
('O04','SLIs and SLOs reflect user-facing reliability',5,FALSE,'Availability is measured but no agreed error budget exists.','Define an SLI, target window and error-budget policy.'),
('O05','Alerts are actionable and tied to user impact',4,TRUE,'Alerts identify service, symptom and runbook.','Alert on sustained symptoms rather than noisy single samples.'),
('O06','Telemetry retention and privacy are governed',4,FALSE,'Retention and sensitive-field filters need formal review.','Set retention, access controls and redaction before collecting production data.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Telemetry signal families implemented',3,3,'signals')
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
 RAISE NOTICE 'Day 118: stored % controls with % total weight',n,w;
END $$;
COMMIT;
