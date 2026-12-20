#!/usr/bin/env python3
"""Day 112: Web Deployment. Dependency-free engineering readiness assessment.
This educational lab evaluates sample evidence only; it does not operate infrastructure.
Run: python day_112_web_deployment.py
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
    Control("W01", "Domain records point to the intended endpoint", 5, True, "The A/AAAA or CNAME records match the current deployment target.", "Verify authoritative DNS answers and document record ownership."),
    Control("W02", "HTTPS certificates are valid and renewed", 5, True, "The certificate chain and hostname are verified.", "Automate issuance and renewal and alert on expiry."),
    Control("W03", "HTTP redirects to HTTPS", 4, True, "Plain HTTP requests are redirected without exposing application data.", "Use a permanent redirect after verifying the HTTPS endpoint."),
    Control("W04", "The reverse proxy hides private upstream ports", 5, True, "Only the proxy is public; the app listens on a private interface.", "Bind application ports privately and restrict firewall ingress."),
    Control("W05", "Proxy limits and forwarding headers are configured", 4, False, "Request-size limits and trusted forwarding-header rules need review.", "Set body-size and timeout limits and trust forwarded headers only from known proxies."),
    Control("W06", "Deployment smoke tests verify user-visible routes", 4, True, "The homepage and health endpoint are checked after release.", "Run an external HTTPS smoke test and verify expected status and headers."),
]
METRIC = Metric("Deployment smoke checks passed", 5, 6, "checks")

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
    print("DAY 112: WEB DEPLOYMENT | READINESS REPORT")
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
