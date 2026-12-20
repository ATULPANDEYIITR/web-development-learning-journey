# Day 114: Production Deployment

## Learning objective

Release a versioned application safely using environment separation, health verification, progressive traffic and rollback.

This lab translates the topic into a repeatable engineering review. The same six example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the logic can be compared across languages.

The programs are educational assessment tools. They do not modify an operating system, deploy software, provision resources or connect to production. Perform real operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Development, staging and production environments
2. Immutable artifacts and release versioning
3. Configuration and secret injection
4. Blue-green and canary deployment strategies
5. Readiness checks and post-deployment verification
6. Rollback triggers and database migration safety

## Practical reference: Example progressive release policy

Review every setting and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
release:
  strategy: canary
  steps:
    - traffic_percent: 5
      observe_minutes: 10
    - traffic_percent: 25
      observe_minutes: 10
    - traffic_percent: 50
      observe_minutes: 15
    - traffic_percent: 100
      observe_minutes: 15
  abort_when:
    error_rate_percent_above: 1.0
    p95_latency_ms_above: 500
    readiness_failures_above: 0
  rollback_to: previous_healthy_release
```

## Assessment model

Each implementation evaluates six controls. Every control has a positive weight, an evidence statement and a remediation action.

```text
Readiness (%) = 100 x sum(weights for passed controls) / sum(all control weights)
```

| Score | Interpretation |
|---:|---|
| 90% to 100% | Ready for engineering review |
| 75% to below 90% | Conditional, remediate open controls |
| Below 75% | Blocked, high-priority work required |

These bands are learning aids, not a security certification or guarantee of production safety. The example data scores **65.52%** (19/29 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| R01 | The production artifact is the tested build | 5 | Pass | Promote the same immutable artifact through staging and production. |
| R02 | Environment configuration is external to the image | 5 | Pass | Keep secrets outside images, repositories and build logs. |
| R03 | Readiness checks pass before traffic is shifted | 5 | Pass | Check application readiness, database access and critical dependencies. |
| R04 | Traffic rollout has measurable stop conditions | 5 | Gap | Define thresholds and automatically pause or roll back when they are exceeded. |
| R05 | Database migrations support safe deployment order | 4 | Pass | Use expand-and-contract migrations and verify rollback limitations. |
| R06 | Rollback procedure is tested | 5 | Gap | Run a rollback exercise and document data migration recovery steps. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_114_production_deployment.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reports. |
| `day_114_production_deployment.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_114_production_deployment.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_114_production_deployment.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_114_production_deployment.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_114_production_deployment.py
```

Node.js 18+:
```bash
node day_114_production_deployment.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_114_production_deployment.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_114_production_deployment.java
java Day114ProductionDeployment
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_114_production_deployment.sql
```
The SQL script writes to its own schema, `learning_day_114`, and can be run again safely to refresh the sample records.

## Hands-on exercise

Deploy a second version to staging, test its health endpoint, route a small percentage of test traffic to it, and trigger a rollback using a deliberate failing health check.

## Completion criteria

Production receives only the tested artifact, rollout stages have explicit thresholds, secrets remain external, and rollback restores the previous healthy release.

Before marking the day complete:
1. Run all four language implementations.
2. Execute the PostgreSQL script and inspect the summary and remediation queries.
3. Change at least one control and one metric value, then rerun the programs.
4. Explain why the remediation actions matter in a real environment.
5. Keep credentials, tokens, private keys and production connection strings out of source control.

## Review questions

1. Which open control creates the greatest operational risk?
2. What evidence would prove that it works in a real environment?
3. Which checks should run automatically in CI, and which require operational review?
4. What failure scenario should be tested before the system is considered ready?

## Key takeaway

Release a versioned application safely using environment separation, health verification, progressive traffic and rollback. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
