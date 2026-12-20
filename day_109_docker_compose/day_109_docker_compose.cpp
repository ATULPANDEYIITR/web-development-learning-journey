/*
 * Day 109: Docker Compose
 * Dependency-free C++17 docker compose engineering readiness lab.
 * Evaluates sample evidence only; it does not operate infrastructure.
 *
 * Build: g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_docker_compose.cpp -o readiness_lab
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
    {"C01", "Every service has an explicit image or build context", 5, true, "The web, API, database and cache services have reproducible definitions.", "Pin images and keep build contexts small with a .dockerignore file."},
    {"C02", "Internal service communication uses service names", 4, true, "The API resolves the database by its Compose service name.", "Avoid hard-coded container IP addresses."},
    {"C03", "Database data is stored in a named volume", 5, true, "Database files survive container recreation.", "Use a named volume and test restore procedures."},
    {"C04", "Service health checks represent real readiness", 5, false, "The current health check confirms process existence but not application readiness.", "Check a lightweight readiness endpoint or a database readiness command."},
    {"C05", "Startup dependencies use health conditions", 4, true, "The API waits for the database health condition before initialization.", "Use depends_on with service_healthy where supported."},
    {"C06", "Only required ports are published to the host", 4, true, "The database is kept on the private Compose network.", "Publish only user-facing ports and keep internal services private."},
};

const Metric DOMAIN_METRIC{"Healthy services / declared services", 3, 4, "services"};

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
    std::cout << "DAY 109: DOCKER COMPOSE | ENGINEERING READINESS REPORT\n";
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
