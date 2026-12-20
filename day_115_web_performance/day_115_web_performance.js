"use strict";
/* Day 115: Web Performance. Dependency-free readiness assessment.
 * Evaluates sample evidence only; it does not operate infrastructure.
 * Run: node day_115_web_performance.js
 */
const controls=[
{code:"V01",name:"Largest Contentful Paint is within its target",weight:5,passed:true,evidence:"The representative page loads its main content within the selected budget.",remediation:"Optimize the critical rendering path, server response and hero image."},
{code:"V02",name:"Interaction to Next Paint is measured",weight:5,passed:false,evidence:"Interaction responsiveness has not yet been validated with representative field data.",remediation:"Reduce long tasks, split expensive work and measure real interactions."},
{code:"V03",name:"Cumulative Layout Shift is controlled",weight:5,passed:true,evidence:"Images and embedded areas reserve their dimensions before loading.",remediation:"Set width and height or aspect-ratio for visual media."},
{code:"V04",name:"Images and static assets are optimized",weight:4,passed:true,evidence:"Images use responsive sizes and suitable modern formats.",remediation:"Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media."},
{code:"V05",name:"JavaScript is split and unused code is removed",weight:4,passed:true,evidence:"Route-level chunks reduce the initial bundle.",remediation:"Analyze bundles and defer non-critical code."},
{code:"V06",name:"Caching and performance budgets are monitored",weight:4,passed:false,evidence:"Cache policy is defined but not checked in continuous integration.",remediation:"Set cache headers and enforce size and Web Vitals budgets in CI."},
];
const metric={name:"Largest Contentful Paint / performance budget",numerator:2.1,denominator:2.5,unit:"seconds"};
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
    console.log("DAY 115: WEB PERFORMANCE | READINESS REPORT");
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
