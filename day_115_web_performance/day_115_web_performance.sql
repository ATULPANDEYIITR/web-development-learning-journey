/*
 * Day 115: Web Performance. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_115_web_performance.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_115;
SET LOCAL search_path TO learning_day_115,public;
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
('V01','Largest Contentful Paint is within its target',5,TRUE,'The representative page loads its main content within the selected budget.','Optimize the critical rendering path, server response and hero image.'),
('V02','Interaction to Next Paint is measured',5,FALSE,'Interaction responsiveness has not yet been validated with representative field data.','Reduce long tasks, split expensive work and measure real interactions.'),
('V03','Cumulative Layout Shift is controlled',5,TRUE,'Images and embedded areas reserve their dimensions before loading.','Set width and height or aspect-ratio for visual media.'),
('V04','Images and static assets are optimized',4,TRUE,'Images use responsive sizes and suitable modern formats.','Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media.'),
('V05','JavaScript is split and unused code is removed',4,TRUE,'Route-level chunks reduce the initial bundle.','Analyze bundles and defer non-critical code.'),
('V06','Caching and performance budgets are monitored',4,FALSE,'Cache policy is defined but not checked in continuous integration.','Set cache headers and enforce size and Web Vitals budgets in CI.')
ON CONFLICT(control_code) DO UPDATE SET control_name=EXCLUDED.control_name,
 weight=EXCLUDED.weight,passed=EXCLUDED.passed,evidence=EXCLUDED.evidence,
 remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Largest Contentful Paint / performance budget',2.1,2.5,'seconds')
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
 RAISE NOTICE 'Day 115: stored % controls with % total weight',n,w;
END $$;
COMMIT;
