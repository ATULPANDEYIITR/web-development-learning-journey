/*
 * Day 108: Docker
 * Dependency-free C++17 docker engineering readiness lab.
 * Evaluates sample evidence only; it does not operate infrastructure.
 *
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_docker.cpp -o readiness_lab
 * Run:   ./readiness_lab
 */

#include <iomanip>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

struct Control {
    std::string code;
    std::string name;
    int weight;
    bool passed;
    std::string evidence;
    std::string remediation;
};

struct Metric {
    std::string name;
    double numerator;
    double denominator;
    std::string unit;
};

const std::vector<Control> CONTROLS = {
    {"D01", "A small, pinned base image is selected", 5, true, "The runtime image is version-pinned and excludes build tooling.", "Pin a supported image digest or stable version and remove unnecessary packages."},
    {"D02", "The build uses reproducible dependency installation", 4, true, "Dependencies are locked and installed through the package manager.", "Commit lock files and use deterministic install commands."},
    {"D03", "Build and runtime stages are separated", 4, true, "The final stage copies only compiled output and required runtime files.", "Use a multi-stage Dockerfile and inspect the final image contents."},
    {"D04", "The process runs as a non-root user", 5, false, "The sample image still needs an explicit unprivileged runtime user.", "Create a dedicated user and set USER before the application command."},
    {"D05", "Persistent data and configuration are externalized", 4, true, "Application state is stored outside the disposable container layer.", "Mount a named volume for persistent data and inject configuration at runtime."},
    {"D06", "Health and resource boundaries are defined", 5, false, "A health check and memory/CPU policy are not yet enforced.", "Add a meaningful HEALTHCHECK and set resource limits in deployment configuration."},
};

const Metric DOMAIN_METRIC{"Image size budget usage", 420, 600, "MB"};

struct Result {
    double score;
    double metric_ratio;
    int earned;
    int total;
    int passed_count;
};

void validate_inputs(const std::vector<Control>& items, const Metric& metric) {
    if (items.empty()) throw std::invalid_argument("At least one control is required");
    std::set<std::string> codes;
    for (const auto& item : items) {
        if (item.code.empty() || !codes.insert(item.code).second)
            throw std::invalid_argument("Control codes must be non-empty and unique");
        if (item.weight <= 0)
            throw std::invalid_argument("Control weight must be positive");
    }
    if (metric.denominator <= 0.0 || metric.numerator < 0.0)
        throw std::invalid_argument("Metric values are outside the permitted range");
}

std::string status_for(double score) {
    if (score >= 90.0) return "READY FOR REVIEW";
    if (score >= 75.0) return "CONDITIONAL: REMEDIATE OPEN CONTROLS";
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED";
}

Result assess(const std::vector<Control>& items, const Metric& metric) {
    validate_inputs(items, metric);
    int total = 0, earned = 0, passed = 0;
    for (const auto& item : items) {
        total += item.weight;
        if (item.passed) { earned += item.weight; ++passed; }
    }
    return {
        100.0 * static_cast<double>(earned) / total,
        100.0 * metric.numerator / metric.denominator,
        earned, total, passed
    };
}

void print_report(const Result& r) {
    std::cout << std::string(72, '=') << '\n';
    std::cout << "DAY 108: DOCKER | ENGINEERING READINESS REPORT\n";
    std::cout << std::string(72, '=') << '\n';
    std::cout << std::fixed << std::setprecision(2);
    std::cout << "Weighted score : " << r.score << "%\n";
    std::cout << "Status         : " << status_for(r.score) << '\n';
    std::cout << "Controls       : " << r.passed_count << "/" << CONTROLS.size() << " passed\n";
    std::cout << "Weight earned  : " << r.earned << "/" << r.total << "\n\n";
    std::cout << "CONTROL EVIDENCE\n";
    for (const auto& item : CONTROLS) {
        std::cout << "[" << (item.passed ? "PASS" : "GAP ") << "] "
                  << item.code << " | weight=" << item.weight
                  << " | " << item.name << '\n';
        std::cout << "       Evidence: " << item.evidence << '\n';
        if (!item.passed) std::cout << "       Action  : " << item.remediation << '\n';
    }
    std::cout << "\nDOMAIN METRIC\n";
    std::cout << DOMAIN_METRIC.name << ": " << DOMAIN_METRIC.numerator << "/"
              << DOMAIN_METRIC.denominator << " " << DOMAIN_METRIC.unit << '\n';
    std::cout << "Ratio: " << r.metric_ratio << "%\n";
    std::cout << "\nThe score summarizes the supplied evidence; it is not certification.\n";
    std::cout << std::string(72, '=') << '\n';
}

int main() {
    try {
        print_report(assess(CONTROLS, DOMAIN_METRIC));
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "Assessment failed: " << error.what() << '\n';
        return 1;
    }
}
