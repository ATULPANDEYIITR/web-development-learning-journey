# Day 110: CI/CD

## Learning objective

Automate code validation, testing, packaging and controlled deployment through a repeatable pipeline.

This lab translates the topic into a repeatable engineering review. The same six example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the logic can be compared across languages.

The programs are educational assessment tools. They do not modify an operating system, deploy software, provision resources or connect to production. Perform real operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Continuous integration and continuous delivery/deployment
2. Pipeline stages, jobs and artifacts
3. Pull-request checks and branch policies
4. Dependency caching and reproducible builds
5. Secrets and least-privilege workflow permissions
6. Deployment approvals, rollback and pipeline evidence

## Practical reference: Example GitHub Actions workflow

Review every setting and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
name: web-ci
on:
  pull_request:
  push:
    branches: [main]
permissions:
  contents: read
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
          cache: npm
      - run: npm ci
      - run: npm run lint
      - run: npm test -- --run
      - run: npm run build
  deploy:
    needs: test
    if: github.ref == 'refs/heads/main'
    environment: production
    permissions:
      contents: read
      deployments: write
    runs-on: ubuntu-latest
    steps:
      - run: echo "Deploy the verified artifact here"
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
| P01 | Pull requests trigger automated validation | 5 | Pass | Define explicit pull_request and push triggers. |
| P02 | Formatting, linting and tests run before packaging | 5 | Pass | Fail the pipeline when lint or tests fail. |
| P03 | Build artifacts are immutable and traceable | 4 | Pass | Attach commit SHA, version and checksum metadata. |
| P04 | Workflow permissions follow least privilege | 5 | Gap | Set contents: read by default and grant deploy permissions only to the deploy job. |
| P05 | Deployment uses protected environments | 5 | Pass | Configure environment reviewers and deployment branch restrictions. |
| P06 | Failure and rollback paths are documented | 4 | Gap | Add health verification and a tested rollback command or workflow. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_110_ci_cd.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reports. |
| `day_110_ci_cd.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_110_ci_cd.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_110_ci_cd.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_110_ci_cd.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_110_ci_cd.py
```

Node.js 18+:
```bash
node day_110_ci_cd.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_110_ci_cd.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_110_ci_cd.java
java Day110CiCd
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_110_ci_cd.sql
```
The SQL script writes to its own schema, `learning_day_110`, and can be run again safely to refresh the sample records.

## Hands-on exercise

Introduce a failing test and confirm that the deployment job is skipped. Repair the test and verify that the artifact is tied to the correct commit SHA.

## Completion criteria

Every proposed change receives automated checks, failed checks block deployment, secrets are not printed, and production releases are auditable and reversible.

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

Automate code validation, testing, packaging and controlled deployment through a repeatable pipeline. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
