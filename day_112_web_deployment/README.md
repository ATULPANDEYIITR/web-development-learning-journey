# Day 112: Web Deployment

## Learning objective

Expose an application through DNS, HTTPS and a reverse proxy without exposing private application services.

This lab translates the topic into a repeatable engineering review. The same six example controls are evaluated in Python, JavaScript, C++17, Java 17 and PostgreSQL so that the logic can be compared across languages.

The programs are educational assessment tools. They do not modify an operating system, deploy software, provision resources or connect to production. Perform real operational exercises only in environments you own or are authorized to use.

## Concepts covered

1. Domain names, DNS records and propagation
2. A, AAAA, CNAME and TXT records
3. TLS certificates and HTTPS redirects
4. Reverse proxies and upstream services
5. Headers, request limits and proxy timeouts
6. Production environment configuration and smoke tests

## Practical reference: Example Nginx reverse-proxy server block

Review every setting and replace demonstration credentials, names, hostnames and limits before using the example in a real environment.

```
server {
    listen 80;
    server_name app.example.com;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl http2;
    server_name app.example.com;
    ssl_certificate /etc/letsencrypt/live/app.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/app.example.com/privkey.pem;
    client_max_body_size 10m;
    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_read_timeout 60s;
    }
}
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

These bands are learning aids, not a security certification or guarantee of production safety. The example data scores **85.19%** (23/27 weighted points).

### Control register

| Code | Control | Weight | Example result | Remediation when open |
|---|---|---:|---|---|
| W01 | Domain records point to the intended endpoint | 5 | Pass | Verify authoritative DNS answers and document record ownership. |
| W02 | HTTPS certificates are valid and renewed | 5 | Pass | Automate issuance and renewal and alert on expiry. |
| W03 | HTTP redirects to HTTPS | 4 | Pass | Use a permanent redirect after verifying the HTTPS endpoint. |
| W04 | The reverse proxy hides private upstream ports | 5 | Pass | Bind application ports privately and restrict firewall ingress. |
| W05 | Proxy limits and forwarding headers are configured | 4 | Gap | Set body-size and timeout limits and trust forwarded headers only from known proxies. |
| W06 | Deployment smoke tests verify user-visible routes | 4 | Pass | Run an external HTTPS smoke test and verify expected status and headers. |

## File-by-file implementation

| File | Main learning points |
|---|---|
| `day_112_web_deployment.py` | Dataclasses, validation, weighted scoring, exception handling and remediation reports. |
| `day_112_web_deployment.js` | Objects, Set-based uniqueness, array aggregation, numeric validation and exit status. |
| `day_112_web_deployment.cpp` | C++17 structs, vectors, sets, exceptions and formatted console output. |
| `day_112_web_deployment.java` | Java 17 records, immutable lists, collection validation and result objects. |
| `day_112_web_deployment.sql` | PostgreSQL schemas, constraints, idempotent inserts, indexes, aggregate view, queries and transaction. |

## How to run

Python 3.10+:
```bash
python day_112_web_deployment.py
```

Node.js 18+:
```bash
node day_112_web_deployment.js
```

C++17:
```bash
g++ -std=c++17 -O2 -Wall -Wextra -pedantic day_112_web_deployment.cpp -o readiness_lab
./readiness_lab
```
On Windows PowerShell, run `./readiness_lab.exe` after compiling.

Java 17:
```bash
javac day_112_web_deployment.java
java Day112WebDeployment
```

PostgreSQL:
```bash
createdb web_learning
psql -d web_learning -f day_112_web_deployment.sql
```
The SQL script writes to its own schema, `learning_day_112`, and can be run again safely to refresh the sample records.

## Hands-on exercise

Configure a test domain, verify DNS answers, place the application behind a reverse proxy, test HTTP redirection and inspect the certificate chain.

## Completion criteria

The public domain resolves correctly, HTTPS works with a valid certificate, the application port is not directly exposed, and smoke tests verify the deployed routes.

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

Expose an application through DNS, HTTPS and a reverse proxy without exposing private application services. Reliable engineering depends on repeatable evidence, explicit limits, observable behavior and a tested recovery path rather than configuration alone.
