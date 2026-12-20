/*
 * Day 116: Advanced Web Architecture. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_116_advanced_web_architecture.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_116;
SET LOCAL search_path TO learning_day_116,public;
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
('A01','Business capabilities map to clear modules',5,TRUE,'Core domains have named responsibilities and ownership.','Define bounded contexts around business capabilities, not database tables.'),
('A02','Dependencies point through stable interfaces',5,TRUE,'Modules do not import each other''s private implementation details.','Use public contracts and dependency inversion.'),
('A03','Data ownership is explicit',5,FALSE,'Two modules still update the same business tables.','Assign authoritative ownership and publish changes through APIs or events.'),
('A04','Cross-module communication is observable',4,TRUE,'Important calls and events carry correlation identifiers.','Propagate trace context and record contract-level failures.'),
('A05','Architecture decisions record trade-offs',4,TRUE,'Key decisions describe context, alternatives and consequences.','Maintain short Architecture Decision Records with owners and review dates.'),
('A06','Service boundaries match operational capacity',5,FALSE,'The current team and platform are not yet ready to operate many independent services.','Start with a modular monolith unless independent scaling or ownership justifies extraction.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Documented architecture decisions',6,8,'decisions')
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
 RAISE NOTICE 'Day 116: stored % controls with % total weight',n,w;
END $$;
COMMIT;
