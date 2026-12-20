# Day 116: Advanced Web Architecture

## Learning objective

Choose a maintainable application architecture and define service boundaries based on business capabilities and operational needs.

This lab turns the topic into a repeatable engineering review. The same six sample controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the algorithm can be compared across languages.

The programs are educational assessment tools. They do not provision resources, change an operating system, deploy software or connect to production. Perform operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Layered architecture and separation of concerns
2. Modular monoliths and bounded contexts
3. Microservices and service ownership
4. Synchronous APIs versus asynchronous messaging
5. API gateways and service discovery
6. Data ownership, coupling and architecture decision records

## Practical reference: Example modular monolith boundaries

Review settings and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
Web application
  |
Application layer
  |
  +-- Identity module
  |     +-- users, sessions, roles
  +-- Billing module
  |     +-- plans, invoices, payments
  +-- Projects module
  |     +-- workspaces, tasks, membership
  +-- Notifications module
        +-- email, in-app events

Modules expose public interfaces. Private tables and internal classes
are not imported directly by other modules.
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

These bands are learning aids, not certification or a guarantee of production safety. The sample data scores **64.29%** (18/28 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| A01 | Business capabilities map to clear modules | 5 | Pass | Define bounded contexts around business capabilities, not database tables. |
| A02 | Dependencies point through stable interfaces | 5 | Pass | Use public contracts and dependency inversion. |
| A03 | Data ownership is explicit | 5 | Gap | Assign authoritative ownership and publish changes through APIs or events. |
| A04 | Cross-module communication is observable | 4 | Pass | Propagate trace context and record contract-level failures. |
| A05 | Architecture decisions record trade-offs | 4 | Pass | Maintain short Architecture Decision Records with owners and review dates. |
| A06 | Service boundaries match operational capacity | 5 | Gap | Start with a modular monolith unless independent scaling or ownership justifies extraction. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_116_advanced_web_architecture.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reporting. |
| `day_116_advanced_web_architecture.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_116_advanced_web_architecture.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_116_advanced_web_architecture.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_116_advanced_web_architecture.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_116_advanced_web_architecture.py
```

Node.js 18+:
```bash
node day_116_advanced_web_architecture.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_116_advanced_web_architecture.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_116_advanced_web_architecture.java
java Day116AdvancedWebArchitecture
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_116_advanced_web_architecture.sql
```
The SQL script creates its own `learning_day_116` schema and can be rerun to refresh the example records.

## Hands-on exercise

Draw the module dependency graph of a small SaaS application. Identify shared tables, cycles and unstable cross-module imports. Propose one boundary improvement.

## Completion criteria

Each module has a clear responsibility, authoritative data ownership is documented, dependencies are acyclic or explicitly justified, and major trade-offs are recorded.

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

Choose a maintainable application architecture and define service boundaries based on business capabilities and operational needs. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
