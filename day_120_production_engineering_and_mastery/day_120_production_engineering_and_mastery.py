#!/usr/bin/env python3
"""Day 120: Production Engineering & Mastery. Dependency-free engineering readiness assessment.
The lab evaluates sample evidence only and does not operate infrastructure.
Run: python day_120_production_engineering_and_mastery.py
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
    Control("M01","Architecture and dependencies are documented",4,True,"The system diagram and important design decisions are available.","Record component owners, data flows and critical dependencies."),
    Control("M02","Security review covers application and infrastructure",5,True,"Authentication, authorization, secrets, dependencies and ingress are reviewed.","Track findings with severity, owner and remediation evidence."),
    Control("M03","Performance and capacity targets are verified",5,True,"Representative load and user-experience tests have results.","Retain test configuration, workload profile and measured limits."),
    Control("M04","Backups have been restored in a test exercise",5,False,"Backups exist, but a full restore has not been measured.","Restore into an isolated environment and record recovery time and data loss."),
    Control("M05","Incident runbooks and alert ownership are clear",4,True,"Critical alerts have a named owner and response steps.","Practice one incident scenario and update the runbook."),
    Control("M06","Release and portfolio evidence is reproducible",4,False,"The project is documented, but a clean-clone release walkthrough is incomplete.","Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough."),
]
METRIC = Metric("Production readiness controls verified",10,12,"controls")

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
    print("DAY 120: PRODUCTION ENGINEERING & MASTERY | READINESS REPORT")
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
