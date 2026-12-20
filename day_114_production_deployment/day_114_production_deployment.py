#!/usr/bin/env python3
"""Day 114: Production Deployment. Dependency-free engineering readiness assessment.
This educational lab evaluates sample evidence only; it does not operate infrastructure.
Run: python day_114_production_deployment.py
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
    Control("R01", "The production artifact is the tested build", 5, True, "The promoted artifact is created once and identified by its source commit.", "Promote the same immutable artifact through staging and production."),
    Control("R02", "Environment configuration is external to the image", 5, True, "Environment-specific values are injected at deployment time.", "Keep secrets outside images, repositories and build logs."),
    Control("R03", "Readiness checks pass before traffic is shifted", 5, True, "The new version passes health and dependency checks.", "Check application readiness, database access and critical dependencies."),
    Control("R04", "Traffic rollout has measurable stop conditions", 5, False, "The canary rollout has no explicit error-rate or latency threshold.", "Define thresholds and automatically pause or roll back when they are exceeded."),
    Control("R05", "Database migrations support safe deployment order", 4, True, "The schema change is designed for backward-compatible rollout.", "Use expand-and-contract migrations and verify rollback limitations."),
    Control("R06", "Rollback procedure is tested", 5, False, "The previous application artifact is available but rollback has not been rehearsed.", "Run a rollback exercise and document data migration recovery steps."),
]
METRIC = Metric("Healthy canary requests", 998, 1000, "requests")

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
    print("DAY 114: PRODUCTION DEPLOYMENT | READINESS REPORT")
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
