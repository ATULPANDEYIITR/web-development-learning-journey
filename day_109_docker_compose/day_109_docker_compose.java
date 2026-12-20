/*
 * Day 109: Docker Compose
 * Dependency-free Java 17 docker compose engineering readiness lab.
 * Evaluates sample evidence only; it does not operate infrastructure.
 *
 * Compile: javac day_109_docker_compose.java
 * Run:     java Day109DockerCompose
 */

import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

class Day109DockerCompose {
    private record Control(String code, String name, int weight,
                           boolean passed, String evidence, String remediation) {}
    private record Metric(String name, double numerator, double denominator, String unit) {}
    private record Result(double score, double metricRatio, int earned,
                          int total, int passedCount, String status) {}

    private static final List<Control> CONTROLS = List.of(
        new Control("C01", "Every service has an explicit image or build context", 5, true, "The web, API, database and cache services have reproducible definitions.", "Pin images and keep build contexts small with a .dockerignore file."),
        new Control("C02", "Internal service communication uses service names", 4, true, "The API resolves the database by its Compose service name.", "Avoid hard-coded container IP addresses."),
        new Control("C03", "Database data is stored in a named volume", 5, true, "Database files survive container recreation.", "Use a named volume and test restore procedures."),
        new Control("C04", "Service health checks represent real readiness", 5, false, "The current health check confirms process existence but not application readiness.", "Check a lightweight readiness endpoint or a database readiness command."),
        new Control("C05", "Startup dependencies use health conditions", 4, true, "The API waits for the database health condition before initialization.", "Use depends_on with service_healthy where supported."),
        new Control("C06", "Only required ports are published to the host", 4, true, "The database is kept on the private Compose network.", "Publish only user-facing ports and keep internal services private.")
    );

    private static final Metric DOMAIN_METRIC =
        new Metric("Healthy services / declared services", 3, 4, "services");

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
        System.out.println("DAY 109: DOCKER COMPOSE | ENGINEERING READINESS REPORT");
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
