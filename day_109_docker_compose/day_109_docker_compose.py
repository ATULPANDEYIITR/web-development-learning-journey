#!/usr/bin/env python3
"""
Day 109: Docker Compose
Dependency-free docker compose engineering readiness lab.

The program evaluates sample evidence and remediation gaps. It does not
operate Docker, change server settings, provision cloud resources or deploy.
Run: python day_109_docker_compose.py
"""
from dataclasses import dataclass
from typing import Any, Dict, List


@dataclass(frozen=True)
class Control:
    code: str
    name: str
    weight: int
    passed: bool
    evidence: str
    remediation: str


@dataclass(frozen=True)
class Metric:
    name: str
    numerator: float
    denominator: float
    unit: str


CONTROLS: List[Control] = [
    Control("C01", "Every service has an explicit image or build context", 5, True, "The web, API, database and cache services have reproducible definitions.", "Pin images and keep build contexts small with a .dockerignore file."),
    Control("C02", "Internal service communication uses service names", 4, True, "The API resolves the database by its Compose service name.", "Avoid hard-coded container IP addresses."),
    Control("C03", "Database data is stored in a named volume", 5, True, "Database files survive container recreation.", "Use a named volume and test restore procedures."),
    Control("C04", "Service health checks represent real readiness", 5, False, "The current health check confirms process existence but not application readiness.", "Check a lightweight readiness endpoint or a database readiness command."),
    Control("C05", "Startup dependencies use health conditions", 4, True, "The API waits for the database health condition before initialization.", "Use depends_on with service_healthy where supported."),
    Control("C06", "Only required ports are published to the host", 4, True, "The database is kept on the private Compose network.", "Publish only user-facing ports and keep internal services private."),
]

METRIC = Metric("Healthy services / declared services", 3, 4, "services")


def validate_inputs(controls: List[Control], metric: Metric) -> None:
    """Validate the assessment before calculating a score."""
    if not controls:
        raise ValueError("At least one control is required")
    seen = set()
    for item in controls:
        if not item.code or item.code in seen:
            raise ValueError("Control codes must be non-empty and unique")
        seen.add(item.code)
        if not isinstance(item.weight, int) or isinstance(item.weight, bool) or item.weight <= 0:
            raise ValueError(f"Invalid weight for {item.code}")
        if not isinstance(item.passed, bool):
            raise ValueError(f"Invalid pass value for {item.code}")
    if metric.denominator <= 0 or metric.numerator < 0:
        raise ValueError("Metric values are outside the permitted range")


def status_for(score: float) -> str:
    if score >= 90:
        return "READY FOR REVIEW"
    if score >= 75:
        return "CONDITIONAL: REMEDIATE OPEN CONTROLS"
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED"


def assess(controls: List[Control], metric: Metric) -> Dict[str, Any]:
    validate_inputs(controls, metric)
    total = sum(item.weight for item in controls)
    earned = sum(item.weight for item in controls if item.passed)
    failed = [item for item in controls if not item.passed]
    score = 100.0 * earned / total
    return {
        "score": score,
        "status": status_for(score),
        "earned": earned,
        "total": total,
        "passed_count": len(controls) - len(failed),
        "failed": failed,
        "metric_ratio": 100.0 * metric.numerator / metric.denominator,
    }


def print_report(result: Dict[str, Any]) -> None:
    print("=" * 72)
    print(f"DAY 109: DOCKER COMPOSE | ENGINEERING READINESS REPORT")
    print("=" * 72)
    print(f"Weighted score : {result['score']:.2f}%")
    print(f"Status         : {result['status']}")
    print(f"Controls       : {result['passed_count']}/{len(CONTROLS)} passed")
    print(f"Weight earned  : {result['earned']}/{result['total']}")
    print("\nCONTROL EVIDENCE")
    for item in CONTROLS:
        label = "PASS" if item.passed else "GAP "
        print(f"[{label}] {item.code} | weight={item.weight} | {item.name}")
        print(f"       Evidence: {item.evidence}")
        if not item.passed:
            print(f"       Action  : {item.remediation}")
    print("\nDOMAIN METRIC")
    print(f"{METRIC.name}: {METRIC.numerator:g}/{METRIC.denominator:g} {METRIC.unit}")
    print(f"Ratio: {result['metric_ratio']:.2f}%")
    print("\nA score summarizes the supplied example evidence; it is not certification.")
    print("Change the controls, evidence and weights to match a real workload.")
    print("=" * 72)


def main() -> None:
    print_report(assess(CONTROLS, METRIC))


if __name__ == "__main__":
    try:
        main()
    except (TypeError, ValueError) as error:
        raise SystemExit(f"Assessment failed: {error}")
