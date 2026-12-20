"use strict";
/* Day 112: Web Deployment. Dependency-free engineering readiness assessment.
 * Evaluates example evidence only; does not provision or modify infrastructure.
 * Run: node day_112_web_deployment.js
 */
const controls = [
    {code:"W01",name:"Domain records point to the intended endpoint",weight:5,passed:true,evidence:"The A/AAAA or CNAME records match the current deployment target.",remediation:"Verify authoritative DNS answers and document record ownership."},
    {code:"W02",name:"HTTPS certificates are valid and renewed",weight:5,passed:true,evidence:"The certificate chain and hostname are verified.",remediation:"Automate issuance and renewal and alert on expiry."},
    {code:"W03",name:"HTTP redirects to HTTPS",weight:4,passed:true,evidence:"Plain HTTP requests are redirected without exposing application data.",remediation:"Use a permanent redirect after verifying the HTTPS endpoint."},
    {code:"W04",name:"The reverse proxy hides private upstream ports",weight:5,passed:true,evidence:"Only the proxy is public; the app listens on a private interface.",remediation:"Bind application ports privately and restrict firewall ingress."},
    {code:"W05",name:"Proxy limits and forwarding headers are configured",weight:4,passed:false,evidence:"Request-size limits and trusted forwarding-header rules need review.",remediation:"Set body-size and timeout limits and trust forwarded headers only from known proxies."},
    {code:"W06",name:"Deployment smoke tests verify user-visible routes",weight:4,passed:true,evidence:"The homepage and health endpoint are checked after release.",remediation:"Run an external HTTPS smoke test and verify expected status and headers."},
];
const metric = {name:"Deployment smoke checks passed",numerator:5,denominator:6,unit:"checks"};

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
    console.log("DAY 112: WEB DEPLOYMENT | READINESS REPORT");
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
