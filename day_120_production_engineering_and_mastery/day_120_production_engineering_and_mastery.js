"use strict";
/* Day 120: Production Engineering & Mastery. Dependency-free readiness assessment.
 * Evaluates sample evidence only; it does not operate infrastructure.
 * Run: node day_120_production_engineering_and_mastery.js
 */
const controls=[
{code:"M01",name:"Architecture and dependencies are documented",weight:4,passed:true,evidence:"The system diagram and important design decisions are available.",remediation:"Record component owners, data flows and critical dependencies."},
{code:"M02",name:"Security review covers application and infrastructure",weight:5,passed:true,evidence:"Authentication, authorization, secrets, dependencies and ingress are reviewed.",remediation:"Track findings with severity, owner and remediation evidence."},
{code:"M03",name:"Performance and capacity targets are verified",weight:5,passed:true,evidence:"Representative load and user-experience tests have results.",remediation:"Retain test configuration, workload profile and measured limits."},
{code:"M04",name:"Backups have been restored in a test exercise",weight:5,passed:false,evidence:"Backups exist, but a full restore has not been measured.",remediation:"Restore into an isolated environment and record recovery time and data loss."},
{code:"M05",name:"Incident runbooks and alert ownership are clear",weight:4,passed:true,evidence:"Critical alerts have a named owner and response steps.",remediation:"Practice one incident scenario and update the runbook."},
{code:"M06",name:"Release and portfolio evidence is reproducible",weight:4,passed:false,evidence:"The project is documented, but a clean-clone release walkthrough is incomplete.",remediation:"Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough."},
];
const metric={name:"Production readiness controls verified",numerator:10,denominator:12,unit:"controls"};
function validate(items,m){
    if(!Array.isArray(items)||items.length===0)throw new TypeError("At least one control is required");
    const seen=new Set();
    for(const x of items){
        if(!x.code||seen.has(x.code))throw new TypeError("Control codes must be unique");
        seen.add(x.code);
        if(!Number.isSafeInteger(x.weight)||x.weight<=0)throw new RangeError("Weight must be positive");
        if(typeof x.passed!=="boolean")throw new TypeError("Pass status must be boolean");
    }
    if(!Number.isFinite(m.numerator)||m.numerator<0||!Number.isFinite(m.denominator)||m.denominator<=0)
        throw new RangeError("Invalid metric");
}
function assess(items,m){
    validate(items,m);
    const total=items.reduce((s,x)=>s+x.weight,0);
    const earned=items.filter(x=>x.passed).reduce((s,x)=>s+x.weight,0);
    const failed=items.filter(x=>!x.passed);
    const score=100*earned/total;
    return {score,earned,total,passed:items.length-failed.length,failed,
        status:score>=90?"READY FOR REVIEW":score>=75?"CONDITIONAL: REMEDIATE OPEN CONTROLS":"BLOCKED: HIGH-PRIORITY WORK REQUIRED",
        metricRatio:100*m.numerator/m.denominator};
}
try{
    const r=assess(controls,metric);
    console.log("DAY 120: PRODUCTION ENGINEERING & MASTERY | READINESS REPORT");
    console.log("Weighted score :",r.score.toFixed(2)+"%");
    console.log("Status         :",r.status);
    console.log("Controls       :",r.passed+"/"+controls.length+" passed");
    console.log("Weight earned  :",r.earned+"/"+r.total+"\n\nCONTROL EVIDENCE");
    for(const x of controls){
        console.log("["+(x.passed?"PASS":"GAP ")+"] "+x.code+" | "+x.name);
        console.log("       Evidence: "+x.evidence);
        if(!x.passed)console.log("       Action  : "+x.remediation);
    }
    console.log("\nDOMAIN METRIC");
    console.log(metric.name+": "+metric.numerator+"/"+metric.denominator+" "+metric.unit);
    console.log("Ratio:",r.metricRatio.toFixed(2)+"%");
    console.log("This score summarizes example evidence; it is not certification.");
}catch(error){console.error("Assessment failed:",error.message);process.exitCode=1;}
