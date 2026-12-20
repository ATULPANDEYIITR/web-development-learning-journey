#!/usr/bin/env python3
"""Day 110: CI/CD. Dependency-free engineering readiness assessment.
This educational lab evaluates sample evidence only; it does not operate infrastructure.
Run: python day_110_ci_cd.py
"""
from dataclasses import dataclass
from typing import Dict, List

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
    Control("P01", "Pull requests trigger automated validation", 5, True, "The workflow runs on pull requests and pushes to the primary branch.", "Define explicit pull_request and push triggers."),
    Control("P02", "Formatting, linting and tests run before packaging", 5, True, "Quality gates execute before the artifact is published.", "Fail the pipeline when lint or tests fail."),
    Control("P03", "Build artifacts are immutable and traceable", 4, True, "The artifact records the source commit and build identifier.", "Attach commit SHA, version and checksum metadata."),
    Control("P04", "Workflow permissions follow least privilege", 5, False, "The sample workflow still grants broader token access than the job needs.", "Set contents: read by default and grant deploy permissions only to the deploy job."),
    Control("P05", "Deployment uses protected environments", 5, True, "Production deployment is associated with an approval-controlled environment.", "Configure environment reviewers and deployment branch restrictions."),
    Control("P06", "Failure and rollback paths are documented", 4, False, "A failed deployment is detected, but rollback is still a manual undocumented step.", "Add health verification and a tested rollback command or workflow."),
]
METRIC = Metric("Successful required pipeline stages", 4, 6, "stages")

def validate(items: List[Control], metric: Metric) -> None:
    if not items:
        raise ValueError("At least one control is required")
    seen = set()
    for item in items:
        if not item.code or item.code in seen:
            raise ValueError("Control codes must be non-empty and unique")
        seen.add(item.code)
        if not isinstance(item.weight, int) or isinstance(item.weight, bool) or item.weight <= 0:
            raise ValueError("Control weights must be positive integers")
        if not isinstance(item.passed, bool):
            raise ValueError("Control pass status must be boolean")
    if metric.numerator < 0 or metric.denominator <= 0:
        raise ValueError("Metric numerator must be non-negative and denominator positive")

def status_for(score: float) -> str:
    if score >= 90:
        return "READY FOR REVIEW"
    if score >= 75:
        return "CONDITIONAL: REMEDIATE OPEN CONTROLS"
    return "BLOCKED: HIGH-PRIORITY WORK REQUIRED"

def assess(items: List[Control], metric: Metric) -> Dict[str, object]:
    validate(items, metric)
    total = sum(x.weight for x in items)
    earned = sum(x.weight for x in items if x.passed)
    failed = [x for x in items if not x.passed]
    score = 100.0 * earned / total
    return {"score":score,"status":status_for(score),"earned":earned,
            "total":total,"passed":len(items)-len(failed),"failed":failed,
            "metric_ratio":100.0*metric.numerator/metric.denominator}

def main() -> None:
    result = assess(CONTROLS, METRIC)
    print("=" * 68)
    print("DAY 110: CI/CD | READINESS REPORT")
    print("=" * 68)
    print(f"Weighted score : {result['score']:.2f}%")
    print(f"Status         : {result['status']}")
    print(f"Controls       : {result['passed']}/{len(CONTROLS)} passed")
    print(f"Weight earned  : {result['earned']}/{result['total']}")
    print("\nCONTROL EVIDENCE")
    for item in CONTROLS:
        print(f"[{'PASS' if item.passed else 'GAP '}] {item.code} | {item.name}")
        print(f"       Evidence: {item.evidence}")
        if not item.passed:
            print(f"       Action  : {item.remediation}")
    print("\nDOMAIN METRIC")
    print(f"{METRIC.name}: {METRIC.numerator:g}/{METRIC.denominator:g} {METRIC.unit}")
    print(f"Ratio: {result['metric_ratio']:.2f}%")
    print("This score summarizes sample evidence; it is not certification.")

if __name__ == "__main__":
    try:
        main()
    except (TypeError, ValueError) as exc:
        raise SystemExit(f"Assessment failed: {exc}")
