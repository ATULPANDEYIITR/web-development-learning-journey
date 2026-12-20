"use strict";
/* Day 116: Advanced Web Architecture. Dependency-free readiness assessment.
 * Evaluates sample evidence only; it does not operate infrastructure.
 * Run: node day_116_advanced_web_architecture.js
 */
const controls=[
{code:"A01",name:"Business capabilities map to clear modules",weight:5,passed:true,evidence:"Core domains have named responsibilities and ownership.",remediation:"Define bounded contexts around business capabilities, not database tables."},
{code:"A02",name:"Dependencies point through stable interfaces",weight:5,passed:true,evidence:"Modules do not import each other's private implementation details.",remediation:"Use public contracts and dependency inversion."},
{code:"A03",name:"Data ownership is explicit",weight:5,passed:false,evidence:"Two modules still update the same business tables.",remediation:"Assign authoritative ownership and publish changes through APIs or events."},
{code:"A04",name:"Cross-module communication is observable",weight:4,passed:true,evidence:"Important calls and events carry correlation identifiers.",remediation:"Propagate trace context and record contract-level failures."},
{code:"A05",name:"Architecture decisions record trade-offs",weight:4,passed:true,evidence:"Key decisions describe context, alternatives and consequences.",remediation:"Maintain short Architecture Decision Records with owners and review dates."},
{code:"A06",name:"Service boundaries match operational capacity",weight:5,passed:false,evidence:"The current team and platform are not yet ready to operate many independent services.",remediation:"Start with a modular monolith unless independent scaling or ownership justifies extraction."},
];
const metric={name:"Documented architecture decisions",numerator:6,denominator:8,unit:"decisions"};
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
    console.log("DAY 116: ADVANCED WEB ARCHITECTURE | READINESS REPORT");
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
