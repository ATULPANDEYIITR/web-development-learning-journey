# Day 108: Docker

## 1. Learning objective

Package an application and its runtime dependencies into a reproducible, portable container image.

This day's lab translates the roadmap topic into a repeatable engineering review. The same example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the approach can be compared across languages.

The programs are **educational assessment tools**. They do not start containers, change Linux permissions, provision cloud infrastructure, deploy software or connect to production systems. Perform operational exercises only in an environment you own or are authorized to use.

## 2. Concepts covered

1. Containers versus virtual machines
2. Images, layers, tags and registries
3. Dockerfile instructions and multi-stage builds
4. Container ports, networks and persistent volumes
5. Environment configuration and secret handling
6. Non-root execution, image scanning and resource limits

## 3. Practical reference

The following example is a starting point for hands-on practice. Review every value and replace demonstration credentials, hostnames and limits before using it in a real environment.

### Example multi-stage Dockerfile

```
FROM node:22-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci
COPY . .
RUN npm run build

FROM node:22-alpine AS runtime
ENV NODE_ENV=production
WORKDIR /app
COPY --from=build /app/dist ./dist
COPY --from=build /app/node_modules ./node_modules
USER node
EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=3s CMD node healthcheck.js
CMD ["node", "dist/server.js"]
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

These bands are learning aids, not a security certification, compliance assessment or guarantee of production safety. The example dataset currently scores **62.96%** (17/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| D01 | A small, pinned base image is selected | 5 | Pass | Pin a supported image digest or stable version and remove unnecessary packages. |
| D02 | The build uses reproducible dependency installation | 4 | Pass | Commit lock files and use deterministic install commands. |
| D03 | Build and runtime stages are separated | 4 | Pass | Use a multi-stage Dockerfile and inspect the final image contents. |
| D04 | The process runs as a non-root user | 5 | Gap | Create a dedicated user and set USER before the application command. |
| D05 | Persistent data and configuration are externalized | 4 | Pass | Mount a named volume for persistent data and inject configuration at runtime. |
| D06 | Health and resource boundaries are defined | 5 | Gap | Add a meaningful HEALTHCHECK and set resource limits in deployment configuration. |

## 5. File-by-file implementation

| File | What it demonstrates |
|---|---|
| `day_108_docker.py` | Python dataclasses, input validation, weighted scoring, failed-control reporting and exception handling. |
| `day_108_docker.js` | JavaScript objects, Set-based uniqueness checks, array aggregation, numeric validation and process exit status. |
| `day_108_docker.cpp` | C++17 structs, vectors, sets, exception-based validation, weighted aggregation and formatted reporting. |
| `day_108_docker.java` | Java 17 records, immutable lists, collection validation, result objects and formatted console output. |
| `day_108_docker.sql` | PostgreSQL schema isolation, constraints, idempotent seed data, indexes, an aggregate view, filtered queries and a transaction. |

The application-language files use the same sample controls and metric. Their purpose is to make the assessment logic comparable while showing language-specific implementation choices.

## 6. Run the programs

### Python

Requires Python 3.10 or later. No third-party packages are required.

```bash
python day_108_docker.py
```

### JavaScript

Requires Node.js 18 or later. No third-party packages are required.

```bash
node day_108_docker.js
```

### C++17

Requires a C++17 compiler such as GCC or Clang.

```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_108_docker.cpp -o readiness_lab
./readiness_lab
```

On Windows PowerShell, run `./readiness_lab.exe` after compiling with a compatible compiler.

### Java 17

```bash
javac day_108_docker.java
java Day108Docker
```

The source file follows the repository's lowercase naming convention. The package-private Java class uses the class name shown in the command.

### PostgreSQL

Create a practice database once, then run the script:

```bash
createdb web_learning
psql -d web_learning -f day_108_docker.sql
```

The SQL script creates its own schema named `learning_day_108`, so it does not need to reuse public application tables. It can be executed again to refresh the sample assessment.

## 7. Expected output

The programs print the weighted readiness score and status, the number of controls that passed, evidence for every control, remediation guidance for every open control, and the domain-specific sample metric.

The exact spacing may differ by language. A successful run means the assessment program completed, not that a real environment has passed an operational audit.

## 8. Hands-on exercise

Build the image, inspect its layers, run it with a named volume, verify the health endpoint, and confirm that the process does not run as root.

## 9. Completion criteria

The image builds from a clean checkout, starts with runtime-only configuration, passes a health check, and preserves required data after container replacement.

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

Package an application and its runtime dependencies into a reproducible, portable container image. A reliable implementation depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
