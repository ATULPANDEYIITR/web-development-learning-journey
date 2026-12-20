"use strict";

/*
 * Day 109: Docker Compose
 * Dependency-free docker compose engineering readiness lab.
 * Evaluates example evidence only. It does not modify infrastructure.
 * Run: node day_109_docker_compose.js
 */

const controls = [
    { code:"C01", name:"Every service has an explicit image or build context", weight:5, passed:true, evidence:"The web, API, database and cache services have reproducible definitions.", remediation:"Pin images and keep build contexts small with a .dockerignore file." },
    { code:"C02", name:"Internal service communication uses service names", weight:4, passed:true, evidence:"The API resolves the database by its Compose service name.", remediation:"Avoid hard-coded container IP addresses." },
    { code:"C03", name:"Database data is stored in a named volume", weight:5, passed:true, evidence:"Database files survive container recreation.", remediation:"Use a named volume and test restore procedures." },
    { code:"C04", name:"Service health checks represent real readiness", weight:5, passed:false, evidence:"The current health check confirms process existence but not application readiness.", remediation:"Check a lightweight readiness endpoint or a database readiness command." },
    { code:"C05", name:"Startup dependencies use health conditions", weight:4, passed:true, evidence:"The API waits for the database health condition before initialization.", remediation:"Use depends_on with service_healthy where supported." },
    { code:"C06", name:"Only required ports are published to the host", weight:4, passed:true, evidence:"The database is kept on the private Compose network.", remediation:"Publish only user-facing ports and keep internal services private." },
];

const metric = {
    name: "Healthy services / declared services",
    numerator: 3,
    denominator: 4,
    unit: "services"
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
    console.log("DAY 109: DOCKER COMPOSE | ENGINEERING READINESS REPORT");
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
