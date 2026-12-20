# Day 118: Observability

## Learning objective

Use correlated logs, metrics and traces to detect failures, explain system behavior and measure service reliability.

This lab turns the topic into a repeatable engineering review. The same six sample controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the algorithm can be compared across languages.

The programs are educational assessment tools. They do not provision resources, change an operating system, deploy software or connect to production. Perform operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Structured logs and severity levels
2. Metrics, labels, counters, gauges and histograms
3. Distributed traces, spans and context propagation
4. OpenTelemetry instrumentation concepts
5. SLI, SLO, SLA and error budgets
6. Dashboards, alerts, health checks and incident response

## Practical reference: Example structured event and SLO definition

Review settings and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
{
  "timestamp": "2026-12-20T10:15:30Z",
  "severity": "ERROR",
  "service": "orders-api",
  "trace_id": "4bf92f3577b34da6a3ce929d0e0e4736",
  "route": "/api/orders",
  "error_code": "DEPENDENCY_TIMEOUT"
}

SLO:
  indicator: successful requests / eligible requests
  target: 99.9%
  window: rolling 30 days
  burn_alert: fast and slow burn-rate windows
```

## Assessment model

Each implementation evaluates six controls. Each control has a positive weight, evidence and a remediation action.

```text
Readiness (%) = 100 x sum(weights for passed controls) / sum(all control weights)
```

| Score | Interpretation |
|---:|---|
| 90% to 100% | Ready for engineering review |
| 75% to below 90% | Conditional, remediate open controls |
| Below 75% | Blocked, high-priority work required |

These bands are learning aids, not certification or a guarantee of production safety. The sample data scores **66.67%** (18/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| O01 | Application logs are structured and useful | 4 | Pass | Use structured JSON and avoid secrets or unnecessary personal data. |
| O02 | Service metrics cover traffic, errors and latency | 5 | Pass | Use histograms for latency and bounded-cardinality labels. |
| O03 | Traces connect cross-service requests | 5 | Pass | Instrument inbound and outbound operations using OpenTelemetry. |
| O04 | SLIs and SLOs reflect user-facing reliability | 5 | Gap | Define an SLI, target window and error-budget policy. |
| O05 | Alerts are actionable and tied to user impact | 4 | Pass | Alert on sustained symptoms rather than noisy single samples. |
| O06 | Telemetry retention and privacy are governed | 4 | Gap | Set retention, access controls and redaction before collecting production data. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_118_observability.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reporting. |
| `day_118_observability.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_118_observability.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_118_observability.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_118_observability.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_118_observability.py
```

Node.js 18+:
```bash
node day_118_observability.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_118_observability.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_118_observability.java
java Day118Observability
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_118_observability.sql
```
The SQL script creates its own `learning_day_118` schema and can be rerun to refresh the example records.

## Hands-on exercise

Define one availability SLI and SLO, create structured request logs, propagate a trace identifier across two services and describe one actionable alert.

## Completion criteria

A production request can be followed across logs and traces, core service metrics are available, an SLO is measurable, and alerts lead to a documented response.

Before marking this day complete:
1. Run all four application-language programs.
2. Execute the PostgreSQL script and inspect its summary and remediation queries.
3. Change at least one control and one metric value, then rerun the programs.
4. Explain why the remediation actions matter in a real environment.
5. Keep credentials, tokens, private keys and production connection strings out of source control.

## Review questions

1. Which open control creates the greatest operational risk?
2. What evidence would prove the control is working in a real environment?
3. Which checks should run automatically in CI and which require an operational review?
4. What failure scenario should be tested before considering the system ready?

## Key takeaway

Use correlated logs, metrics and traces to detect failures, explain system behavior and measure service reliability. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
