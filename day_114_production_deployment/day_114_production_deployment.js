"use strict";
/* Day 114: Production Deployment. Dependency-free engineering readiness assessment.
 * Evaluates example evidence only; does not provision or modify infrastructure.
 * Run: node day_114_production_deployment.js
 */
const controls = [
    {code:"R01",name:"The production artifact is the tested build",weight:5,passed:true,evidence:"The promoted artifact is created once and identified by its source commit.",remediation:"Promote the same immutable artifact through staging and production."},
    {code:"R02",name:"Environment configuration is external to the image",weight:5,passed:true,evidence:"Environment-specific values are injected at deployment time.",remediation:"Keep secrets outside images, repositories and build logs."},
    {code:"R03",name:"Readiness checks pass before traffic is shifted",weight:5,passed:true,evidence:"The new version passes health and dependency checks.",remediation:"Check application readiness, database access and critical dependencies."},
    {code:"R04",name:"Traffic rollout has measurable stop conditions",weight:5,passed:false,evidence:"The canary rollout has no explicit error-rate or latency threshold.",remediation:"Define thresholds and automatically pause or roll back when they are exceeded."},
    {code:"R05",name:"Database migrations support safe deployment order",weight:4,passed:true,evidence:"The schema change is designed for backward-compatible rollout.",remediation:"Use expand-and-contract migrations and verify rollback limitations."},
    {code:"R06",name:"Rollback procedure is tested",weight:5,passed:false,evidence:"The previous application artifact is available but rollback has not been rehearsed.",remediation:"Run a rollback exercise and document data migration recovery steps."},
];
const metric = {name:"Healthy canary requests",numerator:998,denominator:1000,unit:"requests"};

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
    console.log("DAY 114: PRODUCTION DEPLOYMENT | READINESS REPORT");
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
