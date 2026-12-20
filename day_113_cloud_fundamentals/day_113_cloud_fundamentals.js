"use strict";
/* Day 113: Cloud Fundamentals. Dependency-free engineering readiness assessment.
 * Evaluates example evidence only; does not provision or modify infrastructure.
 * Run: node day_113_cloud_fundamentals.js
 */
const controls = [
    {code:"F01",name:"Workloads are placed in an appropriate compute model",weight:4,passed:true,evidence:"The workload's runtime and scaling profile are documented.",remediation:"Compare virtual machines, containers and serverless using workload requirements."},
    {code:"F02",name:"Data storage matches access and durability needs",weight:5,passed:true,evidence:"Persistent records and static objects use suitable storage classes.",remediation:"Separate transactional databases from object storage and define retention."},
    {code:"F03",name:"Network boundaries and ingress are explicit",weight:5,passed:true,evidence:"Public ingress is limited to the load-balancer layer.",remediation:"Place databases and internal services in private subnets."},
    {code:"F04",name:"Availability design covers a failure domain",weight:5,passed:false,evidence:"The sample design depends on one availability zone.",remediation:"Distribute critical workloads across independent zones and test failover."},
    {code:"F05",name:"Identity and secret access follow least privilege",weight:5,passed:true,evidence:"Workloads use scoped identities rather than embedded long-lived keys.",remediation:"Prefer short-lived workload identities and narrowly scoped policies."},
    {code:"F06",name:"Monthly cost and budget alerts are defined",weight:4,passed:false,evidence:"Egress and managed-service charges are not included in the estimate.",remediation:"Model compute, storage, requests, backup and data transfer, then configure alerts."},
];
const metric = {name:"Estimated monthly spend / budget",numerator:760,denominator:1000,unit:"USD"};

function validate(items,m) {
    if (!Array.isArray(items) || items.length===0) throw new TypeError("At least one control is required");
    const seen=new Set();
    for (const x of items) {
        if (!x.code || seen.has(x.code)) throw new TypeError("Control codes must be unique");
        seen.add(x.code);
        if (!Number.isSafeInteger(x.weight) || x.weight<=0) throw new RangeError("Weight must be positive");
        if (typeof x.passed!=="boolean") throw new TypeError("Pass value must be boolean");
    }
    if (!Number.isFinite(m.numerator) || m.numerator<0 ||
        !Number.isFinite(m.denominator) || m.denominator<=0) throw new RangeError("Invalid metric");
}
function statusFor(score) {
    if (score>=90) return "READY FOR REVIEW";
    if (score>=75) return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
}
function assess(items,m) {
    validate(items,m);
    const total=items.reduce((s,x)=>s+x.weight,0);
    const earned=items.filter(x=>x.passed).reduce((s,x)=>s+x.weight,0);
    const failed=items.filter(x=>!x.passed);
    const score=100*earned/total;
    return {score,status:statusFor(score),earned,total,passed:items.length-failed.length,
        failed,metricRatio:100*m.numerator/m.denominator};
}
try {
    const r=assess(controls,metric);
    console.log("=".repeat(68));
    console.log("DAY 113: CLOUD FUNDAMENTALS | READINESS REPORT");
    console.log("Weighted score :",r.score.toFixed(2)+"%");
    console.log("Status         :",r.status);
    console.log("Controls       :",r.passed+"/"+controls.length+" passed");
    console.log("Weight earned  :",r.earned+"/"+r.total);
    console.log("\nCONTROL EVIDENCE");
    for (const x of controls) {
        console.log("["+(x.passed?"PASS":"GAP ")+"] "+x.code+" | "+x.name);
        console.log("       Evidence: "+x.evidence);
        if (!x.passed) console.log("       Action  : "+x.remediation);
    }
    console.log("\nDOMAIN METRIC");
    console.log(metric.name+": "+metric.numerator+"/"+metric.denominator+" "+metric.unit);
    console.log("Ratio:",r.metricRatio.toFixed(2)+"%");
    console.log("This score summarizes sample evidence; it is not certification.");
} catch (error) {
    console.error("Assessment failed:",error.message);
    process.exitCode=1;
}
