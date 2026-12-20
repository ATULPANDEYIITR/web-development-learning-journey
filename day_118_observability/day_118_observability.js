"use strict";
/* Day 118: Observability. Dependency-free readiness assessment.
 * Evaluates sample evidence only; it does not operate infrastructure.
 * Run: node day_118_observability.js
 */
const controls=[
{code:"O01",name:"Application logs are structured and useful",weight:4,passed:true,evidence:"Logs include timestamp, severity, service and correlation identifiers.",remediation:"Use structured JSON and avoid secrets or unnecessary personal data."},
{code:"O02",name:"Service metrics cover traffic, errors and latency",weight:5,passed:true,evidence:"Request rate, error rate and latency distributions are measured.",remediation:"Use histograms for latency and bounded-cardinality labels."},
{code:"O03",name:"Traces connect cross-service requests",weight:5,passed:true,evidence:"Trace context is propagated across service boundaries.",remediation:"Instrument inbound and outbound operations using OpenTelemetry."},
{code:"O04",name:"SLIs and SLOs reflect user-facing reliability",weight:5,passed:false,evidence:"Availability is measured but no agreed error budget exists.",remediation:"Define an SLI, target window and error-budget policy."},
{code:"O05",name:"Alerts are actionable and tied to user impact",weight:4,passed:true,evidence:"Alerts identify service, symptom and runbook.",remediation:"Alert on sustained symptoms rather than noisy single samples."},
{code:"O06",name:"Telemetry retention and privacy are governed",weight:4,passed:false,evidence:"Retention and sensitive-field filters need formal review.",remediation:"Set retention, access controls and redaction before collecting production data."},
];
const metric={name:"Telemetry signal families implemented",numerator:3,denominator:3,unit:"signals"};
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
    console.log("DAY 118: OBSERVABILITY | READINESS REPORT");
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
