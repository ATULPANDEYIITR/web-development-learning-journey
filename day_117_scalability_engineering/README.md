# Day 117: Scalability Engineering

## Learning objective

Estimate system capacity and design horizontal scaling, load balancing, caching, queueing and database growth strategies.

This lab turns the topic into a repeatable engineering review. The same six sample controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the algorithm can be compared across languages.

The programs are educational assessment tools. They do not provision resources, change an operating system, deploy software or connect to production. Perform operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Vertical versus horizontal scaling
2. Load balancing and health-aware routing
3. Stateless application instances
4. Database connection pools, replicas and partitioning
5. Cache hit rate, invalidation and hot keys
6. Queues, back-pressure, rate limits and CDN distribution

## Practical reference: Example Nginx upstream load balancing

Review settings and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
upstream web_backend {
    least_conn;
    server 10.0.1.10:3000 max_fails=3 fail_timeout=10s;
    server 10.0.2.10:3000 max_fails=3 fail_timeout=10s;
    keepalive 64;
}

server {
    listen 443 ssl;
    location / {
        proxy_http_version 1.1;
        proxy_set_header Connection "";
        proxy_pass http://web_backend;
    }
}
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

These bands are learning aids, not certification or a guarantee of production safety. The sample data scores **71.43%** (20/28 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| S01 | Application instances are stateless | 5 | Pass | Move shared session state to a suitable external store. |
| S02 | Load balancing excludes unhealthy instances | 5 | Pass | Use readiness checks and connection draining. |
| S03 | Database connections are bounded | 5 | Pass | Calculate total connections across all replicas and leave administrative headroom. |
| S04 | Cache policy defines freshness and invalidation | 4 | Gap | Set TTLs, event-driven invalidation and a strategy for hot keys. |
| S05 | Queues apply back-pressure and bounded retries | 5 | Pass | Use exponential backoff, idempotency keys and queue-depth alerts. |
| S06 | Capacity is tested above expected peak | 4 | Gap | Run realistic load tests and document the saturation point. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_117_scalability_engineering.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reporting. |
| `day_117_scalability_engineering.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_117_scalability_engineering.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_117_scalability_engineering.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_117_scalability_engineering.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_117_scalability_engineering.py
```

Node.js 18+:
```bash
node day_117_scalability_engineering.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_117_scalability_engineering.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_117_scalability_engineering.java
java Day117ScalabilityEngineering
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_117_scalability_engineering.sql
```
The SQL script creates its own `learning_day_117` schema and can be rerun to refresh the example records.

## Hands-on exercise

Estimate the maximum database connection count from application replica count and per-instance pool size. Simulate a failing instance and measure how much traffic remains serviceable.

## Completion criteria

The application can add instances without session loss, unhealthy nodes are removed, databases and queues have explicit limits, and peak capacity is measured.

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

Estimate system capacity and design horizontal scaling, load balancing, caching, queueing and database growth strategies. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
