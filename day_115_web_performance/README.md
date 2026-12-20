# Day 115: Web Performance

## Learning objective

Measure the user experience, identify bottlenecks and improve loading, responsiveness and visual stability.

This lab turns the topic into a repeatable engineering review. The same six sample controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the algorithm can be compared across languages.

The programs are educational assessment tools. They do not provision resources, change an operating system, deploy software or connect to production. Perform operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Core Web Vitals: LCP, INP and CLS
2. Navigation and resource timing
3. Image sizing, modern formats and lazy loading
4. JavaScript bundle analysis and code splitting
5. Browser, CDN and HTTP caching
6. Performance budgets, Lighthouse and field monitoring

## Practical reference: Example performance budget

Review settings and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
{
  "budgets": {
    "lcp_seconds": 2.5,
    "inp_milliseconds": 200,
    "cls": 0.1,
    "initial_javascript_kb": 200,
    "initial_css_kb": 100
  },
  "checks": [
    "measure representative mobile pages",
    "compare field data over time",
    "fail CI when bundle budgets are exceeded"
  ]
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

These bands are learning aids, not certification or a guarantee of production safety. The sample data scores **66.67%** (18/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| V01 | Largest Contentful Paint is within its target | 5 | Pass | Optimize the critical rendering path, server response and hero image. |
| V02 | Interaction to Next Paint is measured | 5 | Gap | Reduce long tasks, split expensive work and measure real interactions. |
| V03 | Cumulative Layout Shift is controlled | 5 | Pass | Set width and height or aspect-ratio for visual media. |
| V04 | Images and static assets are optimized | 4 | Pass | Generate appropriately sized AVIF/WebP assets and lazy-load off-screen media. |
| V05 | JavaScript is split and unused code is removed | 4 | Pass | Analyze bundles and defer non-critical code. |
| V06 | Caching and performance budgets are monitored | 4 | Gap | Set cache headers and enforce size and Web Vitals budgets in CI. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_115_web_performance.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reporting. |
| `day_115_web_performance.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_115_web_performance.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_115_web_performance.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_115_web_performance.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_115_web_performance.py
```

Node.js 18+:
```bash
node day_115_web_performance.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_115_web_performance.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_115_web_performance.java
java Day115WebPerformance
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_115_web_performance.sql
```
The SQL script creates its own `learning_day_115` schema and can be rerun to refresh the example records.

## Hands-on exercise

Run Lighthouse on a representative mobile page, record LCP/INP/CLS, inspect the largest network resources and make one measurable optimization.

## Completion criteria

Performance is measured on representative pages, the main Web Vitals have defined targets, and regressions are visible through repeatable tests or field monitoring.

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

Measure the user experience, identify bottlenecks and improve loading, responsiveness and visual stability. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
