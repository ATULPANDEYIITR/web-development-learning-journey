# Day 109: Docker Compose

## 1. Learning objective

Describe and operate a multi-container application as one repeatable application stack.

This day's lab translates the roadmap topic into a repeatable engineering review. The same example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the approach can be compared across languages.

The programs are **educational assessment tools**. They do not start containers, change Linux permissions, provision cloud infrastructure, deploy software or connect to production systems. Perform operational exercises only in an environment you own or are authorized to use.

## 2. Concepts covered

1. Compose services, images and build contexts
2. Service discovery and internal DNS
3. Port publishing versus container ports
4. Named volumes and bridge networks
5. Environment files and configuration
6. Health checks, dependency conditions and lifecycle commands

## 3. Practical reference

The following example is a starting point for hands-on practice. Review every value and replace demonstration credentials, hostnames and limits before using it in a real environment.

### Example Compose stack

```
services:
  web:
    build: ./web
    ports: ["8080:3000"]
    depends_on:
      api:
        condition: service_healthy
  api:
    build: ./api
    environment:
      DATABASE_URL: postgresql://app:change-me@db:5432/app
    depends_on:
      db:
        condition: service_healthy
    healthcheck:
      test: ["CMD", "node", "healthcheck.js"]
      interval: 15s
      timeout: 3s
      retries: 5
  db:
    image: postgres:17
    environment:
      POSTGRES_DB: app
      POSTGRES_USER: app
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes: ["postgres_data:/var/lib/postgresql/data"]
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U app -d app"]
      interval: 10s
      timeout: 5s
      retries: 5
volumes:
  postgres_data:
```

## 4. Assessment model

Each implementation evaluates six controls. Every control has a positive weight, an evidence statement and a remediation action. The weighted score is:

```text
Readiness (%) = 100 x sum(weights for passed controls) / sum(all control weights)
```

The demonstration uses these interpretation bands:

| Score | Interpretation |
|---:|---|
| 90% to 100% | Ready for engineering review |
| 75% to below 90% | Conditional, remediate open controls |
| Below 75% | Blocked, high-priority work required |

These bands are learning aids, not a security certification, compliance assessment or guarantee of production safety. The example dataset currently scores **81.48%** (22/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| C01 | Every service has an explicit image or build context | 5 | Pass | Pin images and keep build contexts small with a .dockerignore file. |
| C02 | Internal service communication uses service names | 4 | Pass | Avoid hard-coded container IP addresses. |
| C03 | Database data is stored in a named volume | 5 | Pass | Use a named volume and test restore procedures. |
| C04 | Service health checks represent real readiness | 5 | Gap | Check a lightweight readiness endpoint or a database readiness command. |
| C05 | Startup dependencies use health conditions | 4 | Pass | Use depends_on with service_healthy where supported. |
| C06 | Only required ports are published to the host | 4 | Pass | Publish only user-facing ports and keep internal services private. |

## 5. File-by-file implementation

| File | What it demonstrates |
|---|---|
| `day_109_docker_compose.py` | Python dataclasses, input validation, weighted scoring, failed-control reporting and exception handling. |
| `day_109_docker_compose.js` | JavaScript objects, Set-based uniqueness checks, array aggregation, numeric validation and process exit status. |
| `day_109_docker_compose.cpp` | C++17 structs, vectors, sets, exception-based validation, weighted aggregation and formatted reporting. |
| `day_109_docker_compose.java` | Java 17 records, immutable lists, collection validation, result objects and formatted console output. |
| `day_109_docker_compose.sql` | PostgreSQL schema isolation, constraints, idempotent seed data, indexes, an aggregate view, filtered queries and a transaction. |

The application-language files use the same sample controls and metric. Their purpose is to make the assessment logic comparable while showing language-specific implementation choices.

## 6. Run the programs

### Python

Requires Python 3.10 or later. No third-party packages are required.

```bash
python day_109_docker_compose.py
```

### JavaScript

Requires Node.js 18 or later. No third-party packages are required.

```bash
node day_109_docker_compose.js
```

### C++17

Requires a C++17 compiler such as GCC or Clang.

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_109_docker_compose.cpp -o readiness_lab
./readiness_lab
```

On Windows PowerShell, run `./readiness_lab.exe` after compiling with a compatible compiler.

### Java 17

```bash
javac day_109_docker_compose.java
java Day109DockerCompose
```

The source file follows the repository's lowercase naming convention. The package-private Java class uses the class name shown in the command.

### PostgreSQL

Create a practice database once, then run the script:

```bash
createdb web_learning
psql -d web_learning -f day_109_docker_compose.sql
```

The SQL script creates its own schema named `learning_day_109`, so it does not need to reuse public application tables. It can be executed again to refresh the sample assessment.

## 7. Expected output

The programs print the weighted readiness score and status, the number of controls that passed, evidence for every control, remediation guidance for every open control, and the domain-specific sample metric.

The exact spacing may differ by language. A successful run means the assessment program completed, not that a real environment has passed an operational audit.

## 8. Hands-on exercise

Start the stack, inspect service logs, stop and recreate the API, and verify that the database volume retains its records.

## 9. Completion criteria

A fresh machine can start the full stack with one documented command, services become ready in dependency order, and persistent data survives container replacement.

Before marking this day complete:
- Run all four application-language programs.
- Execute the PostgreSQL script and inspect the summary view and remediation query.
- Change at least one control result and one metric value, then rerun the programs.
- Explain why the remediation actions matter for a real deployment.
- Keep credentials, tokens, private keys and production connection strings out of source control.

## 10. Further engineering questions

1. Which control would create the greatest operational risk if it remained open?
2. What evidence would prove that the control is working in a real production environment?
3. Which checks should run automatically in CI, and which require an operational review?
4. What failure scenario should be tested before the system is considered ready?

## 11. Key takeaway

Describe and operate a multi-container application as one repeatable application stack. A reliable implementation depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
