# Day 111: Linux for Web Developers

## Learning objective

Use Linux process, file, permission, service, networking and log tools to operate a web application safely.

This lab translates the topic into a repeatable engineering review. The same six example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the logic can be compared across languages.

The programs are educational assessment tools. They do not modify an operating system, deploy software, provision resources or connect to production. Perform real operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Filesystem hierarchy and navigation
2. Users, groups, ownership and permission bits
3. Processes, signals, ports and resource inspection
4. Environment variables and service management
5. SSH key authentication and secure remote access
6. System logs, journalctl and shell pipelines

## Practical reference: Useful Linux operations commands

Review every setting and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
# Identify the current user and groups
id

# Inspect ownership and permissions
ls -la /srv/web-app
stat /srv/web-app/.env

# Restrict a private SSH key
chmod 600 ~/.ssh/id_ed25519

# Inspect processes and listening ports
ps aux
ss -tulpn

# Inspect service state and recent logs
systemctl status web-app
journalctl -u web-app --since "1 hour ago"

# Validate SSH configuration before reload
sudo sshd -t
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

These bands are learning aids, not a security certification or guarantee of production safety. The example data scores **81.48%** (22/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| L01 | Application files have a dedicated owner and group | 4 | Pass | Use a dedicated service user and avoid running applications as root. |
| L02 | Sensitive files use restrictive permissions | 5 | Pass | Apply least-privilege permissions such as 600 for private keys. |
| L03 | The service is supervised and restarts safely | 5 | Pass | Use systemd or an equivalent supervisor with restart limits. |
| L04 | Remote access uses key-based authentication | 5 | Gap | Install public keys, verify access, then disable password login where policy permits. |
| L05 | Logs are retained and searchable | 4 | Pass | Use journald or centralized logging with a defined retention policy. |
| L06 | Open ports and running processes are reviewed | 4 | Pass | Inspect listening sockets and disable unused services. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_111_linux_for_web_developers.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reports. |
| `day_111_linux_for_web_developers.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_111_linux_for_web_developers.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_111_linux_for_web_developers.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_111_linux_for_web_developers.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_111_linux_for_web_developers.py
```

Node.js 18+:
```bash
node day_111_linux_for_web_developers.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_111_linux_for_web_developers.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_111_linux_for_web_developers.java
java Day111LinuxForWebDevelopers
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_111_linux_for_web_developers.sql
```
The SQL script writes to its own schema, `learning_day_111`, and can be run again safely to refresh the sample records.

## Hands-on exercise

Create a non-root service account, deploy a test service, restrict its files, inspect its listening port, and retrieve its logs after intentionally stopping it.

## Completion criteria

The application runs under a dedicated user, private material is not world-readable, SSH access is controlled, and operators can diagnose a failed service using logs and process tools.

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

Use Linux process, file, permission, service, networking and log tools to operate a web application safely. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
