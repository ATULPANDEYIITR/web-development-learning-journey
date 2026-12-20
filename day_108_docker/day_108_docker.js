"use strict";

/*
 * Day 108: Docker
 * Dependency-free docker engineering readiness lab.
 * Evaluates example evidence only. It does not modify infrastructure.
 * Run: node day_108_docker.js
 */

const controls = [
    { code:"D01", name:"A small, pinned base image is selected", weight:5, passed:true, evidence:"The runtime image is version-pinned and excludes build tooling.", remediation:"Pin a supported image digest or stable version and remove unnecessary packages." },
    { code:"D02", name:"The build uses reproducible dependency installation", weight:4, passed:true, evidence:"Dependencies are locked and installed through the package manager.", remediation:"Commit lock files and use deterministic install commands." },
    { code:"D03", name:"Build and runtime stages are separated", weight:4, passed:true, evidence:"The final stage copies only compiled output and required runtime files.", remediation:"Use a multi-stage Dockerfile and inspect the final image contents." },
    { code:"D04", name:"The process runs as a non-root user", weight:5, passed:false, evidence:"The sample image still needs an explicit unprivileged runtime user.", remediation:"Create a dedicated user and set USER before the application command." },
    { code:"D05", name:"Persistent data and configuration are externalized", weight:4, passed:true, evidence:"Application state is stored outside the disposable container layer.", remediation:"Mount a named volume for persistent data and inject configuration at runtime." },
    { code:"D06", name:"Health and resource boundaries are defined", weight:5, passed:false, evidence:"A health check and memory/CPU policy are not yet enforced.", remediation:"Add a meaningful HEALTHCHECK and set resource limits in deployment configuration." },
];

const metric = {
    name: "Image size budget usage",
    numerator: 420,
    denominator: 600,
    unit: "MB"
};

function validateInputs(items, measurement) {
    if (!Array.isArray(items) || items.length === 0) {
        throw new TypeError("At least one control is required");
    }
    const seen = new Set();
    for (const item of items) {
        if (typeof item.code !== "string" || !item.code || seen.has(item.code)) {
            throw new TypeError("Control codes must be non-empty and unique");
        }
        seen.add(item.code);
        if (!Number.isSafeInteger(item.weight) || item.weight <= 0) {
            throw new RangeError("Control weight must be a positive integer");
        }
        if (typeof item.passed !== "boolean") {
            throw new TypeError("Control pass status must be boolean");
        }
    }
    if (!Number.isFinite(measurement.numerator) || measurement.numerator < 0 ||
        !Number.isFinite(measurement.denominator) || measurement.denominator <= 0) {
        throw new RangeError("Metric values are outside the permitted range");
    }
}

function statusFor(score) {
    if (score >= 90) return "READY FOR REVIEW";
    if (score >= 75) return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
}

function assess(items, measurement) {
    validateInputs(items, measurement);
    const total = items.reduce((sum, item) => sum + item.weight, 0);
    const earned = items.filter(item => item.passed)
        .reduce((sum, item) => sum + item.weight, 0);
    const failed = items.filter(item => !item.passed);
    const score = 100 * earned / total;
    return {
        score,
        status: statusFor(score),
        earned,
        total,
        passedCount: items.length - failed.length,
        failed,
        metricRatio: 100 * measurement.numerator / measurement.denominator
    };
}

function printReport(result) {
    console.log("=".repeat(72));
    console.log("DAY 108: DOCKER | ENGINEERING READINESS REPORT");
    console.log("=".repeat(72));
    console.log("Weighted score :", result.score.toFixed(2) + "%");
    console.log("Status         :", result.status);
    console.log("Controls       :", result.passedCount + "/" + controls.length + " passed");
    console.log("Weight earned  :", result.earned + "/" + result.total);
    console.log("\nCONTROL EVIDENCE");
    for (const item of controls) {
        console.log("[" + (item.passed ? "PASS" : "GAP ") + "] " +
            item.code + " | weight=" + item.weight + " | " + item.name);
        console.log("       Evidence: " + item.evidence);
        if (!item.passed) console.log("       Action  : " + item.remediation);
    }
    console.log("\nDOMAIN METRIC");
    console.log(metric.name + ": " + metric.numerator + "/" +
        metric.denominator + " " + metric.unit);
    console.log("Ratio:", result.metricRatio.toFixed(2) + "%");
    console.log("\nThe score summarizes the supplied evidence; it is not certification.");
    console.log("=".repeat(72));
}

try {
    printReport(assess(controls, metric));
} catch (error) {
    console.error("Assessment failed:", error.message);
    process.exitCode = 1;
}
