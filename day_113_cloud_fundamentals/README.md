# Day 113: Cloud Fundamentals

## Learning objective

Understand cloud infrastructure building blocks and estimate the cost, availability and security impact of deployment choices.

This lab translates the topic into a repeatable engineering review. The same six example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the logic can be compared across languages.

The programs are educational assessment tools. They do not modify an operating system, deploy software, provision resources or connect to production. Perform real operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Compute instances, containers and serverless workloads
2. Object, block and file storage
3. Managed relational and NoSQL databases
4. Virtual networks, subnets, firewalls and load balancers
5. Regions, availability zones and fault domains
6. Shared-responsibility model, IAM and cost estimation

## Practical reference: Provider-neutral cloud layout

Review every setting and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
Internet
  |
Managed DNS
  |
Public load balancer / WAF
  |
Private application subnets across two availability zones
  |
Managed database with backups and multi-zone failover
  |
Object storage for uploads and static assets

Cross-cutting controls:
- IAM workload identities and least-privilege policies
- Centralized logs, metrics and audit events
- Encryption in transit and at rest
- Budget alerts, tagging and cost allocation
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

These bands are learning aids, not a security certification or guarantee of production safety. The example data scores **67.86%** (19/28 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| F01 | Workloads are placed in an appropriate compute model | 4 | Pass | Compare virtual machines, containers and serverless using workload requirements. |
| F02 | Data storage matches access and durability needs | 5 | Pass | Separate transactional databases from object storage and define retention. |
| F03 | Network boundaries and ingress are explicit | 5 | Pass | Place databases and internal services in private subnets. |
| F04 | Availability design covers a failure domain | 5 | Gap | Distribute critical workloads across independent zones and test failover. |
| F05 | Identity and secret access follow least privilege | 5 | Pass | Prefer short-lived workload identities and narrowly scoped policies. |
| F06 | Monthly cost and budget alerts are defined | 4 | Gap | Model compute, storage, requests, backup and data transfer, then configure alerts. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_113_cloud_fundamentals.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reports. |
| `day_113_cloud_fundamentals.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_113_cloud_fundamentals.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_113_cloud_fundamentals.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_113_cloud_fundamentals.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_113_cloud_fundamentals.py
```

Node.js 18+:
```bash
node day_113_cloud_fundamentals.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_113_cloud_fundamentals.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_113_cloud_fundamentals.java
java Day113CloudFundamentals
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_113_cloud_fundamentals.sql
```
The SQL script writes to its own schema, `learning_day_113`, and can be run again safely to refresh the sample records.

## Hands-on exercise

Estimate a monthly environment for a small SaaS workload. Include compute hours, database storage, object storage, backups, outbound traffic and monitoring.

## Completion criteria

The architecture separates public and private resources, identifies failure domains, documents shared-responsibility controls, and includes a defensible cost estimate.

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

Understand cloud infrastructure building blocks and estimate the cost, availability and security impact of deployment choices. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
