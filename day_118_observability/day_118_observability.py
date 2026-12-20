#!/usr/bin/env python3
"""Day 118: Observability. Dependency-free engineering readiness assessment.
The lab evaluates sample evidence only and does not operate infrastructure.
Run: python day_118_observability.py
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
    Control("O01","Application logs are structured and useful",4,True,"Logs include timestamp, severity, service and correlation identifiers.","Use structured JSON and avoid secrets or unnecessary personal data."),
    Control("O02","Service metrics cover traffic, errors and latency",5,True,"Request rate, error rate and latency distributions are measured.","Use histograms for latency and bounded-cardinality labels."),
    Control("O03","Traces connect cross-service requests",5,True,"Trace context is propagated across service boundaries.","Instrument inbound and outbound operations using OpenTelemetry."),
    Control("O04","SLIs and SLOs reflect user-facing reliability",5,False,"Availability is measured but no agreed error budget exists.","Define an SLI, target window and error-budget policy."),
    Control("O05","Alerts are actionable and tied to user impact",4,True,"Alerts identify service, symptom and runbook.","Alert on sustained symptoms rather than noisy single samples."),
    Control("O06","Telemetry retention and privacy are governed",4,False,"Retention and sensitive-field filters need formal review.","Set retention, access controls and redaction before collecting production data."),
]
METRIC = Metric("Telemetry signal families implemented",3,3,"signals")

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
    print("DAY 118: OBSERVABILITY | READINESS REPORT")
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
