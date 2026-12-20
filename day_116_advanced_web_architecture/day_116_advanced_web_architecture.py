#!/usr/bin/env python3
"""Day 116: Advanced Web Architecture. Dependency-free engineering readiness assessment.
The lab evaluates sample evidence only and does not operate infrastructure.
Run: python day_116_advanced_web_architecture.py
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
    Control("A01","Business capabilities map to clear modules",5,True,"Core domains have named responsibilities and ownership.","Define bounded contexts around business capabilities, not database tables."),
    Control("A02","Dependencies point through stable interfaces",5,True,"Modules do not import each other's private implementation details.","Use public contracts and dependency inversion."),
    Control("A03","Data ownership is explicit",5,False,"Two modules still update the same business tables.","Assign authoritative ownership and publish changes through APIs or events."),
    Control("A04","Cross-module communication is observable",4,True,"Important calls and events carry correlation identifiers.","Propagate trace context and record contract-level failures."),
    Control("A05","Architecture decisions record trade-offs",4,True,"Key decisions describe context, alternatives and consequences.","Maintain short Architecture Decision Records with owners and review dates."),
    Control("A06","Service boundaries match operational capacity",5,False,"The current team and platform are not yet ready to operate many independent services.","Start with a modular monolith unless independent scaling or ownership justifies extraction."),
]
METRIC = Metric("Documented architecture decisions",6,8,"decisions")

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
    print("DAY 116: ADVANCED WEB ARCHITECTURE | READINESS REPORT")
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
