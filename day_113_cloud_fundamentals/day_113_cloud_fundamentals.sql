/*
 * Day 113: Cloud Fundamentals. PostgreSQL evidence register and readiness report.
 * Run: createdb web_learning && psql -d web_learning -f day_113_cloud_fundamentals.sql
 * Re-runnable: sample rows use ON CONFLICT updates.
 */
BEGIN;
CREATE SCHEMA IF NOT EXISTS learning_day_113;
SET LOCAL search_path TO learning_day_113,public;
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
('F01','Workloads are placed in an appropriate compute model',4,TRUE,'The workload''s runtime and scaling profile are documented.','Compare virtual machines, containers and serverless using workload requirements.'),
('F02','Data storage matches access and durability needs',5,TRUE,'Persistent records and static objects use suitable storage classes.','Separate transactional databases from object storage and define retention.'),
('F03','Network boundaries and ingress are explicit',5,TRUE,'Public ingress is limited to the load-balancer layer.','Place databases and internal services in private subnets.'),
('F04','Availability design covers a failure domain',5,FALSE,'The sample design depends on one availability zone.','Distribute critical workloads across independent zones and test failover.'),
('F05','Identity and secret access follow least privilege',5,TRUE,'Workloads use scoped identities rather than embedded long-lived keys.','Prefer short-lived workload identities and narrowly scoped policies.'),
('F06','Monthly cost and budget alerts are defined',4,FALSE,'Egress and managed-service charges are not included in the estimate.','Model compute, storage, requests, backup and data transfer, then configure alerts.')
ON CONFLICT(control_code) DO UPDATE SET
 control_name=EXCLUDED.control_name,weight=EXCLUDED.weight,passed=EXCLUDED.passed,
 evidence=EXCLUDED.evidence,remediation=EXCLUDED.remediation,assessed_at=CURRENT_TIMESTAMP;
INSERT INTO operational_measurement(measurement_code,metric_name,numerator,denominator,unit)
VALUES('primary_ratio','Estimated monthly spend / budget',760,1000,'USD')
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
 RAISE NOTICE 'Day 113: stored % controls with % total weight',n,w;
END $$;
COMMIT;
