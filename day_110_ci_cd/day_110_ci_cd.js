"use strict";
/* Day 110: CI/CD. Dependency-free engineering readiness assessment.
 * Evaluates example evidence only; does not provision or modify infrastructure.
 * Run: node day_110_ci_cd.js
 */
const controls = [
    {code:"P01",name:"Pull requests trigger automated validation",weight:5,passed:true,evidence:"The workflow runs on pull requests and pushes to the primary branch.",remediation:"Define explicit pull_request and push triggers."},
    {code:"P02",name:"Formatting, linting and tests run before packaging",weight:5,passed:true,evidence:"Quality gates execute before the artifact is published.",remediation:"Fail the pipeline when lint or tests fail."},
    {code:"P03",name:"Build artifacts are immutable and traceable",weight:4,passed:true,evidence:"The artifact records the source commit and build identifier.",remediation:"Attach commit SHA, version and checksum metadata."},
    {code:"P04",name:"Workflow permissions follow least privilege",weight:5,passed:false,evidence:"The sample workflow still grants broader token access than the job needs.",remediation:"Set contents: read by default and grant deploy permissions only to the deploy job."},
    {code:"P05",name:"Deployment uses protected environments",weight:5,passed:true,evidence:"Production deployment is associated with an approval-controlled environment.",remediation:"Configure environment reviewers and deployment branch restrictions."},
    {code:"P06",name:"Failure and rollback paths are documented",weight:4,passed:false,evidence:"A failed deployment is detected, but rollback is still a manual undocumented step.",remediation:"Add health verification and a tested rollback command or workflow."},
];
const metric = {name:"Successful required pipeline stages",numerator:4,denominator:6,unit:"stages"};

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
    console.log("DAY 110: CI/CD | READINESS REPORT");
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
