/*
 * Day 117: Scalability Engineering. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_117_scalability_engineering.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_117;
SET LOCAL search_path TO learning_day_117,public;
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
('S01','Application instances are stateless',5,TRUE,'User session state is not tied to a single process.','Move shared session state to a suitable external store.'),
('S02','Load balancing excludes unhealthy instances',5,TRUE,'Health checks remove instances that cannot serve traffic.','Use readiness checks and connection draining.'),
('S03','Database connections are bounded',5,TRUE,'The connection pool has an explicit maximum.','Calculate total connections across all replicas and leave administrative headroom.'),
('S04','Cache policy defines freshness and invalidation',4,FALSE,'Hot reads are cached, but invalidation behavior is not fully defined.','Set TTLs, event-driven invalidation and a strategy for hot keys.'),
('S05','Queues apply back-pressure and bounded retries',5,TRUE,'Workers retry transient failures with limits and dead-letter handling.','Use exponential backoff, idempotency keys and queue-depth alerts.'),
('S06','Capacity is tested above expected peak',4,FALSE,'Load testing has not yet covered the forecast peak plus safety margin.','Run realistic load tests and document the saturation point.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Tested request demand served',8500,10000,'requests/second')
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
 RAISE NOTICE 'Day 117: stored % controls with % total weight',n,w;
END $$;
COMMIT;
