#!/usr/bin/env python3
"""Day 111: Linux for Web Developers. Dependency-free engineering readiness assessment.
This educational lab evaluates sample evidence only; it does not operate infrastructure.
Run: python day_111_linux_for_web_developers.py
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
    Control("L01", "Application files have a dedicated owner and group", 4, True, "The service account owns only the files it needs.", "Use a dedicated service user and avoid running applications as root."),
    Control("L02", "Sensitive files use restrictive permissions", 5, True, "Environment and private key files are not readable by all users.", "Apply least-privilege permissions such as 600 for private keys."),
    Control("L03", "The service is supervised and restarts safely", 5, True, "The service manager tracks the application process.", "Use systemd or an equivalent supervisor with restart limits."),
    Control("L04", "Remote access uses key-based authentication", 5, False, "Password-based SSH access has not yet been disabled.", "Install public keys, verify access, then disable password login where policy permits."),
    Control("L05", "Logs are retained and searchable", 4, True, "Service logs include timestamps and can be queried by unit.", "Use journald or centralized logging with a defined retention policy."),
    Control("L06", "Open ports and running processes are reviewed", 4, True, "The host exposes only documented service ports.", "Inspect listening sockets and disable unused services."),
]
METRIC = Metric("Linux hardening controls passed", 5, 6, "controls")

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
    print("DAY 111: LINUX FOR WEB DEVELOPERS | READINESS REPORT")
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
