"use strict";
/* Day 111: Linux for Web Developers. Dependency-free engineering readiness assessment.
 * Evaluates example evidence only; does not provision or modify infrastructure.
 * Run: node day_111_linux_for_web_developers.js
 */
const controls = [
    {code:"L01",name:"Application files have a dedicated owner and group",weight:4,passed:true,evidence:"The service account owns only the files it needs.",remediation:"Use a dedicated service user and avoid running applications as root."},
    {code:"L02",name:"Sensitive files use restrictive permissions",weight:5,passed:true,evidence:"Environment and private key files are not readable by all users.",remediation:"Apply least-privilege permissions such as 600 for private keys."},
    {code:"L03",name:"The service is supervised and restarts safely",weight:5,passed:true,evidence:"The service manager tracks the application process.",remediation:"Use systemd or an equivalent supervisor with restart limits."},
    {code:"L04",name:"Remote access uses key-based authentication",weight:5,passed:false,evidence:"Password-based SSH access has not yet been disabled.",remediation:"Install public keys, verify access, then disable password login where policy permits."},
    {code:"L05",name:"Logs are retained and searchable",weight:4,passed:true,evidence:"Service logs include timestamps and can be queried by unit.",remediation:"Use journald or centralized logging with a defined retention policy."},
    {code:"L06",name:"Open ports and running processes are reviewed",weight:4,passed:true,evidence:"The host exposes only documented service ports.",remediation:"Inspect listening sockets and disable unused services."},
];
const metric = {name:"Linux hardening controls passed",numerator:5,denominator:6,unit:"controls"};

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
    console.log("DAY 111: LINUX FOR WEB DEVELOPERS | READINESS REPORT");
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
