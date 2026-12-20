/*
 * Day 108: Docker
 * Dependency-free Java 17 docker engineering readiness lab.
 * Evaluates sample evidence only; it does not operate infrastructure.
 *
 * Compile: javac day_108_docker.java
 * Run:     java Day108Docker
 */

import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

class Day108Docker {
    private record Control(String code, String name, int weight,
                           boolean passed, String evidence, String remediation) {}
    private record Metric(String name, double numerator, double denominator, String unit) {}
    private record Result(double score, double metricRatio, int earned,
                          int total, int passedCount, String status) {}

    private static final List<Control> CONTROLS = List.of(
        new Control("D01", "A small, pinned base image is selected", 5, true, "The runtime image is version-pinned and excludes build tooling.", "Pin a supported image digest or stable version and remove unnecessary packages."),
        new Control("D02", "The build uses reproducible dependency installation", 4, true, "Dependencies are locked and installed through the package manager.", "Commit lock files and use deterministic install commands."),
        new Control("D03", "Build and runtime stages are separated", 4, true, "The final stage copies only compiled output and required runtime files.", "Use a multi-stage Dockerfile and inspect the final image contents."),
        new Control("D04", "The process runs as a non-root user", 5, false, "The sample image still needs an explicit unprivileged runtime user.", "Create a dedicated user and set USER before the application command."),
        new Control("D05", "Persistent data and configuration are externalized", 4, true, "Application state is stored outside the disposable container layer.", "Mount a named volume for persistent data and inject configuration at runtime."),
        new Control("D06", "Health and resource boundaries are defined", 5, false, "A health check and memory/CPU policy are not yet enforced.", "Add a meaningful HEALTHCHECK and set resource limits in deployment configuration.")
    );

    private static final Metric DOMAIN_METRIC =
        new Metric("Image size budget usage", 420, 600, "MB");

    private static void validateInputs(List<Control> items, Metric metric) {
        if (items == null || items.isEmpty())
            throw new IllegalArgumentException("At least one control is required");
        Set<String> codes = new HashSet<>();
        for (Control item : items) {
            if (item.code() == null || item.code().isBlank() || !codes.add(item.code()))
                throw new IllegalArgumentException("Control codes must be non-empty and unique");
            if (item.weight() <= 0)
                throw new IllegalArgumentException("Control weight must be positive");
        }
        if (!Double.isFinite(metric.numerator()) || metric.numerator() < 0 ||
            !Double.isFinite(metric.denominator()) || metric.denominator() <= 0)
            throw new IllegalArgumentException("Metric values are outside the permitted range");
    }

    private static String statusFor(double score) {
        if (score >= 90.0) return "READY FOR REVIEW";
        if (score >= 75.0) return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
        return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
    }

    private static Result assess(List<Control> items, Metric metric) {
        validateInputs(items, metric);
        int total = 0, earned = 0, passed = 0;
        for (Control item : items) {
            total += item.weight();
            if (item.passed()) { earned += item.weight(); passed++; }
        }
        double score = 100.0 * earned / total;
        return new Result(score, 100.0 * metric.numerator() / metric.denominator(),
            earned, total, passed, statusFor(score));
    }

    private static void printReport(Result r) {
        System.out.println("=".repeat(72));
        System.out.println("DAY 108: DOCKER | ENGINEERING READINESS REPORT");
        System.out.println("=".repeat(72));
        System.out.printf(Locale.ROOT, "Weighted score : %.2f%%%n", r.score());
        System.out.println("Status         : " + r.status());
        System.out.println("Controls       : " + r.passedCount() + "/" + CONTROLS.size() + " passed");
        System.out.println("Weight earned  : " + r.earned() + "/" + r.total());
        System.out.println("\nCONTROL EVIDENCE");
        for (Control item : CONTROLS) {
            System.out.printf(Locale.ROOT, "[%s] %s | weight=%d | %s%n",
                item.passed() ? "PASS" : "GAP ", item.code(), item.weight(), item.name());
            System.out.println("       Evidence: " + item.evidence());
            if (!item.passed()) System.out.println("       Action  : " + item.remediation());
        }
        System.out.println("\nDOMAIN METRIC");
        System.out.println(DOMAIN_METRIC.name() + ": " + DOMAIN_METRIC.numerator() + "/" +
            DOMAIN_METRIC.denominator() + " " + DOMAIN_METRIC.unit());
        System.out.printf(Locale.ROOT, "Ratio: %.2f%%%n", r.metricRatio());
        System.out.println("\nThe score summarizes the supplied evidence; it is not certification.");
        System.out.println("=".repeat(72));
    }

    public static void main(String[] args) {
        try {
            printReport(assess(CONTROLS, DOMAIN_METRIC));
        } catch (RuntimeException error) {
            System.err.println("Assessment failed: " + error.getMessage());
            System.exit(1);
        }
    }
}
