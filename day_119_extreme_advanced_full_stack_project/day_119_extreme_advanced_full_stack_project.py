#!/usr/bin/env python3
"""Day 119: Extreme Advanced Full-Stack Project. Dependency-free engineering readiness assessment.
The lab evaluates sample evidence only and does not operate infrastructure.
Run: python day_119_extreme_advanced_full_stack_project.py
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
    Control("X01","Tenant identity is enforced at every data boundary",5,True,"API queries are scoped to the authenticated tenant.","Derive tenant context from a verified identity and enforce it in repository queries."),
    Control("X02","Authentication and authorization are separate",5,True,"Authentication establishes identity and RBAC checks permissions.","Centralize policy checks and deny by default."),
    Control("X03","Critical writes use transactions and constraints",5,True,"Database constraints protect uniqueness and referential integrity.","Use transactions for multi-step writes and test concurrent requests."),
    Control("X04","Background work is idempotent and retry-safe",4,False,"The queue retries jobs but duplicate execution is not yet fully protected.","Use idempotency keys, bounded retries and dead-letter handling."),
    Control("X05","Realtime events do not bypass authorization",5,True,"Subscriptions verify tenant and resource access.","Authorize every subscription and avoid broadcasting private payloads."),
    Control("X06","The application has automated tests and deployment gates",5,False,"Core tests exist, but production deployment still lacks a complete release gate.","Add integration tests, migration checks, image scanning and deployment smoke tests."),
]
METRIC = Metric("SaaS acceptance tests completed",18,24,"tests")

def validate(items: List[Control], metric: Metric) -> None:
    if not items:
        raise ValueError("At least one control is required")
    seen = set()
    for item in items:
        if not item.code or item.code in seen:
            raise ValueError("Control codes must be non-empty and unique")
        seen.add(item.code)
        if not isinstance(item.weight,int) or isinstance(item.weight,bool) or item.weight<=0:
            raise ValueError("Weights must be positive integers")
        if not isinstance(item.passed,bool):
            raise ValueError("Pass status must be boolean")
    if metric.numerator<0 or metric.denominator<=0:
        raise ValueError("Metric numerator must be non-negative and denominator positive")

def assess(items: List[Control], metric: Metric) -> Dict[str, object]:
    validate(items,metric)
    total=sum(x.weight for x in items)
    earned=sum(x.weight for x in items if x.passed)
    failed=[x for x in items if not x.passed]
    score=100.0*earned/total
    status=("READY FOR REVIEW" if score>=90 else
            "CONDITIONAL: REMEDIATE OPEN CONTROLS" if score>=75 else
            "BLOCKED: HIGH-PRIORITY WORK REQUIRED")
    return {"score":score,"status":status,"earned":earned,"total":total,
            "passed":len(items)-len(failed),"failed":failed,
            "metric_ratio":100.0*metric.numerator/metric.denominator}

def main() -> None:
    result=assess(CONTROLS,METRIC)
    print("="*68)
    print("DAY 119: EXTREME ADVANCED FULL-STACK PROJECT | READINESS REPORT")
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
    print("This score summarizes example evidence; it is not certification.")

if __name__ == "__main__":
    try:
        main()
    except (TypeError,ValueError) as error:
        raise SystemExit(f"Assessment failed: {error}")
