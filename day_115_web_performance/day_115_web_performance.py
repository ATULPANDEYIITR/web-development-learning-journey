#!/usr/bin/env python3
"""Day 115: Web Performance. Dependency-free engineering readiness assessment.
The lab evaluates sample evidence only and does not operate infrastructure.
Run: python day_115_web_performance.py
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
    Control("V01","Largest Contentful Paint is within its target",5,True,"The representative page loads its main content within the selected budget.","Optimize the critical rendering path, server response and hero image."),
    Control("V02","Interaction to Next Paint is measured",5,False,"Interaction responsiveness has not yet been validated with representative field data.","Reduce long tasks, split expensive work and measure real interactions."),
    Control("V03","Cumulative Layout Shift is controlled",5,True,"Images and embedded areas reserve their dimensions before loading.","Set width and height or aspect-ratio for visual media."),
    Control("V04","Images and static assets are optimized",4,True,"Images use responsive sizes and suitable modern formats.","Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media."),
    Control("V05","JavaScript is split and unused code is removed",4,True,"Route-level chunks reduce the initial bundle.","Analyze bundles and defer non-critical code."),
    Control("V06","Caching and performance budgets are monitored",4,False,"Cache policy is defined but not checked in continuous integration.","Set cache headers and enforce size and Web Vitals budgets in CI."),
]
METRIC = Metric("Largest Contentful Paint / performance budget",2.1,2.5,"seconds")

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
    print("DAY 115: WEB PERFORMANCE | READINESS REPORT")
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
