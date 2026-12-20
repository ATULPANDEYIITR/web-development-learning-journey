#!/usr/bin/env python3
"""
Day 108: Docker
Dependency-free docker engineering readiness lab.

The program evaluates sample evidence and remediation gaps. It does not
operate Docker, change server settings, provision cloud resources or deploy.
Run: python day_108_docker.py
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
    Control("D01", "A small, pinned base image is selected", 5, True, "The runtime image is version-pinned and excludes build tooling.", "Pin a supported image digest or stable version and remove unnecessary packages."),
    Control("D02", "The build uses reproducible dependency installation", 4, True, "Dependencies are locked and installed through the package manager.", "Commit lock files and use deterministic install commands."),
    Control("D03", "Build and runtime stages are separated", 4, True, "The final stage copies only compiled output and required runtime files.", "Use a multi-stage Dockerfile and inspect the final image contents."),
    Control("D04", "The process runs as a non-root user", 5, False, "The sample image still needs an explicit unprivileged runtime user.", "Create a dedicated user and set USER before the application command."),
    Control("D05", "Persistent data and configuration are externalized", 4, True, "Application state is stored outside the disposable container layer.", "Mount a named volume for persistent data and inject configuration at runtime."),
    Control("D06", "Health and resource boundaries are defined", 5, False, "A health check and memory/CPU policy are not yet enforced.", "Add a meaningful HEALTHCHECK and set resource limits in deployment configuration."),
]

METRIC = Metric("Image size budget usage", 420, 600, "MB")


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
    print(f"DAY 108: DOCKER | ENGINEERING READINESS REPORT")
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
