# Day 120: Production Engineering & Mastery

## Learning objective

Perform a final system-design, security, performance, reliability and disaster-recovery review and prepare a credible technical portfolio.

This lab turns the topic into a repeatable engineering review. The same six sample controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the algorithm can be compared across languages.

The programs are educational assessment tools. They do not provision resources, change an operating system, deploy software or connect to production. Perform operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Architecture and threat-model review
2. Security controls, dependency risk and secrets audit
3. Performance and capacity verification
4. Backups, restore testing, RPO and RTO
5. Incident response, runbooks and operational ownership
6. Deployment evidence, documentation and portfolio presentation

## Practical reference: Example disaster-recovery objectives and drill record

Review settings and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
service: saas-platform
recovery_objectives:
  rpo_minutes: 15
  rto_minutes: 60
backup_policy:
  frequency: hourly
  retention_days: 30
restore_drill:
  last_tested: 2026-12-20
  restored_to_isolated_environment: true
  measured_rto_minutes: 42
  measured_data_loss_minutes: 8
  evidence_location: docs/disaster-recovery/restore-drill.md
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
| M01 | Architecture and dependencies are documented | 4 | Pass | Record component owners, data flows and critical dependencies. |
| M02 | Security review covers application and infrastructure | 5 | Pass | Track findings with severity, owner and remediation evidence. |
| M03 | Performance and capacity targets are verified | 5 | Pass | Retain test configuration, workload profile and measured limits. |
| M04 | Backups have been restored in a test exercise | 5 | Gap | Restore into an isolated environment and record recovery time and data loss. |
| M05 | Incident runbooks and alert ownership are clear | 4 | Pass | Practice one incident scenario and update the runbook. |
| M06 | Release and portfolio evidence is reproducible | 4 | Gap | Provide setup commands, test evidence, architecture notes and a clean deployment walkthrough. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_120_production_engineering_and_mastery.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reporting. |
| `day_120_production_engineering_and_mastery.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_120_production_engineering_and_mastery.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_120_production_engineering_and_mastery.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_120_production_engineering_and_mastery.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_120_production_engineering_and_mastery.py
```

Node.js 18+:
```bash
node day_120_production_engineering_and_mastery.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_120_production_engineering_and_mastery.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_120_production_engineering_and_mastery.java
java Day120ProductionEngineeringAndMastery
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_120_production_engineering_and_mastery.sql
```
The SQL script creates its own `learning_day_120` schema and can be rerun to refresh the example records.

## Hands-on exercise

Run a final release review. Restore a backup in isolation, measure RPO/RTO, run security and performance checks, and prepare a clean-clone demonstration with architecture documentation.

## Completion criteria

The project has evidence for security, performance, deployment, monitoring and recovery; a tested restore meets documented RPO/RTO; another developer can reproduce the setup from the repository.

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

Perform a final system-design, security, performance, reliability and disaster-recovery review and prepare a credible technical portfolio. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
