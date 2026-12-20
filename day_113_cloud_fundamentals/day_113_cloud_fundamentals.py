#!/usr/bin/env python3
"""Day 113: Cloud Fundamentals. Dependency-free engineering readiness assessment.
This educational lab evaluates sample evidence only; it does not operate infrastructure.
Run: python day_113_cloud_fundamentals.py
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
    Control("F01", "Workloads are placed in an appropriate compute model", 4, True, "The workload's runtime and scaling profile are documented.", "Compare virtual machines, containers and serverless using workload requirements."),
    Control("F02", "Data storage matches access and durability needs", 5, True, "Persistent records and static objects use suitable storage classes.", "Separate transactional databases from object storage and define retention."),
    Control("F03", "Network boundaries and ingress are explicit", 5, True, "Public ingress is limited to the load-balancer layer.", "Place databases and internal services in private subnets."),
    Control("F04", "Availability design covers a failure domain", 5, False, "The sample design depends on one availability zone.", "Distribute critical workloads across independent zones and test failover."),
    Control("F05", "Identity and secret access follow least privilege", 5, True, "Workloads use scoped identities rather than embedded long-lived keys.", "Prefer short-lived workload identities and narrowly scoped policies."),
    Control("F06", "Monthly cost and budget alerts are defined", 4, False, "Egress and managed-service charges are not included in the estimate.", "Model compute, storage, requests, backup and data transfer, then configure alerts."),
]
METRIC = Metric("Estimated monthly spend / budget", 760, 1000, "USD")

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
    print("DAY 113: CLOUD FUNDAMENTALS | READINESS REPORT")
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
