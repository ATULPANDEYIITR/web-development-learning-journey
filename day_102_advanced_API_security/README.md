# Advanced API Security Engineering

## 1. Technical Scope

This project implements an API security system covering four connected security responsibilities:

1. Rate limiting controls request frequency and resource consumption.
2. Input validation controls which data enters application processing.
3. Secrets management controls the lifecycle and protection of credentials.
4. API abuse prevention detects and restricts suspicious activity.

The implementations model an enterprise payment API that receives authenticated requests from external applications.

The primary endpoint is:

`POST /api/v1/payments`

The system separates authentication, authorization, request validation, traffic management, replay prevention, idempotency and security auditing.

These mechanisms address different threats and must operate together.

## 2. Security Architecture

### 2.1 Request processing architecture

A request passes through the following logical pipeline:

Client Application
→ API Gateway
→ IP Access Control
→ Client Rate Limiting
→ Abuse Detection
→ Authentication
→ Signature Verification
→ Replay Protection
→ Authorization
→ Input Validation
→ Idempotency
→ Business Processing
→ Audit Logging
→ Response

A failed security check prevents subsequent business processing.

### 2.2 Security boundaries

| Component | Responsibility |
|---|---|
| API client | Identifies the calling application |
| API credential | Establishes client authentication |
| Secret vault | Protects credential material |
| Request signer | Establishes request integrity |
| Rate limiter | Controls request frequency |
| Replay guard | Rejects duplicate authenticated requests |
| Abuse detector | Identifies repeated suspicious activity |
| Authorization service | Evaluates permissions |
| Input validator | Enforces accepted data structures |
| Idempotency service | Prevents duplicate business operations |
| Audit service | Records security-relevant events |

Authentication and authorization are distinct.

Authentication establishes the identity of a client. Authorization determines whether that authenticated client has permission to perform a particular operation.

A valid API credential does not automatically grant access to every endpoint.

---

## 3. Rate Limiting

### 3.1 Purpose

Rate limiting restricts how frequently an API client or source IP can submit requests.

It protects:

- Application availability.
- Database capacity.
- External service quotas.
- Infrastructure resources.
- Expensive business operations.
- Shared API resources.

It also reduces the impact of automated request flooding.

### 3.2 Sliding-window algorithm

The Python, JavaScript, C++ and Java implementations use timestamp collections to track requests within a defined interval.

For each identity:

1. Retrieve previously recorded request timestamps.
2. Remove timestamps outside the active window.
3. Count remaining requests.
4. Reject the request if the configured limit is reached.
5. Otherwise record the current timestamp.

For a limit of 10 requests per 60 seconds:

\[
R(t)=\sum_{i=1}^{n}
\mathbf{1}(t-60 < t_i \leq t)
\]

A request is accepted when:

\[
R(t)<10
\]

The sliding-window algorithm avoids the boundary problem of a fixed-window counter, where requests can accumulate on opposite sides of a window boundary.

### 3.3 Rate-limiting strategies

| Algorithm | Mechanism | Main trade-off |
|---|---|---|
| Fixed window | Counts requests within fixed intervals | Can allow boundary bursts |
| Sliding window | Tracks activity within a moving interval | Requires timestamp or bucket storage |
| Token bucket | Refills tokens over time | Allows controlled bursts |
| Leaky bucket | Processes requests at a controlled rate | Can introduce queuing delays |

The PostgreSQL model includes an algorithm classification field. Its database counter procedure implements atomic fixed-window accounting. The application implementations use sliding-window tracking.

A production distributed API should use a shared rate-limit store or gateway-level enforcement. Independent in-memory counters on multiple application instances do not provide a globally accurate quota.

### 3.4 Multiple rate-limit identities

The implementations distinguish:

- Client identity: limits an individual API consumer.
- IP address: limits traffic from a source address.
- Endpoint identity: allows different endpoints to have different quotas.

This distinction prevents a client from avoiding a client-specific quota simply by distributing requests across multiple source addresses.

IP limits must account for legitimate users sharing NAT gateways and corporate proxies.

---

## 4. Input Validation

### 4.1 Validation objectives

Input validation establishes whether an incoming request conforms to the expected API contract.

The payment example accepts:

| Field | Type | Rule |
|---|---|---|
| name | String | Required, non-empty, maximum 256 characters |
| email | String | Valid email structure, maximum 254 characters |
| amount | Number | Greater than zero and at most 1,000,000 |
| metadata | Object | Optional, maximum 10 fields |

Unexpected fields are rejected.

The implementation also checks:

- Request body size.
- JSON structure.
- Data types.
- Numeric ranges.
- Non-finite numeric values.
- Metadata field names.
- Metadata value sizes.
- HTTP method.
- Endpoint path.

### 4.2 Allowlist validation

The system uses an allowlist rather than accepting arbitrary fields.

An allowlist defines the fields and values that are permitted.

This reduces the risk of mass assignment, where an attacker supplies additional fields that unintentionally modify protected application properties.

For example, an attacker might submit:

`{"name":"Customer","amount":2500,"is_admin":true}`

The payment API rejects the unexpected `is_admin` property.

### 4.3 Validation versus sanitization

Validation and sanitization are different operations.

- Validation determines whether data conforms to the required contract.
- Sanitization transforms data into a safe representation for a particular use.

For example, trimming a customer's name removes unnecessary surrounding whitespace.

HTML escaping should occur when rendering HTML. SQL parameterization should occur when executing database queries. Neither should be replaced by generic input sanitization.

The PostgreSQL implementation uses JSONB validation and relational constraints to provide additional integrity checks.

Application-level validation remains necessary because database constraints cannot replace complete API contract validation.

### 4.4 Defensive parsing

Request bodies are subject to size limits before processing.

JSON parsing failures are rejected.

The implementations avoid accepting arbitrary nested structures and unrestricted metadata.

Production implementations should also impose:

- Maximum JSON nesting depth.
- Maximum array lengths.
- Maximum header sizes.
- Maximum request-processing time.
- Content-type restrictions.
- Strict character encoding.
- Request decompression limits.

These controls reduce memory exhaustion and parser abuse.

---

## 5. Secrets Management

### 5.1 Secret types

An API security system may use:

- API keys.
- Client secrets.
- HMAC signing keys.
- OAuth client credentials.
- Access tokens.
- Refresh tokens.
- Database credentials.
- Service-to-service authentication credentials.

These values must not be treated as ordinary application configuration.

### 5.2 Credential lifecycle

The implemented credential lifecycle is:

Credential Creation
→ Secure Distribution
→ Authentication
→ Rotation
→ Revocation
→ Expiration

The Python, JavaScript and Java programs implement credential registration, rotation and revocation.

The SQL schema stores credential fingerprints and version information rather than raw secrets.

### 5.3 HMAC request signing

HMAC provides message authentication using a shared secret.

The request signature is calculated over a canonical representation containing:

- HTTP method.
- Request path.
- Timestamp.
- Nonce.
- SHA-256 hash of the request body.

The canonical request is signed with HMAC-SHA256.

\[
S=HMAC_{SHA256}(K,M)
\]

Where:

- \(K\) represents the shared secret.
- \(M\) represents the canonical request.
- \(S\) represents the generated signature.

The receiver independently calculates the expected signature and compares it with the supplied signature.

Constant-time comparison reduces timing information exposed through signature comparison.

A signature proves possession of the signing secret and integrity of the signed request. It does not provide confidentiality.

HTTPS is still required.

### 5.4 Secret rotation

Rotation replaces an existing credential with a new version.

The database procedure:

1. Locks the existing credential.
2. Confirms that it is active.
3. Revokes the previous version.
4. Creates the replacement version.
5. Records the rotation event.
6. Commits the changes transactionally.

The old credential cannot continue authenticating after revocation.

Production systems may implement a controlled overlap period, but the old and new credentials must have clearly defined validity periods.

### 5.5 Secret storage requirements

Production secrets should be maintained using an appropriate secrets manager or hardware-backed key-management service.

Important controls include:

- Encryption at rest.
- Restricted access.
- Credential versioning.
- Rotation automation.
- Access auditing.
- Revocation procedures.
- Separation between development and production credentials.
- Prevention of secrets appearing in logs.
- Secure backup and recovery.

The example programs use in-memory secret stores for demonstration. They are not persistent production vaults.

---

## 6. Request Authentication and Authorization

### 6.1 Authentication

Authentication verifies that an API request comes from a registered client.

The example uses:

- Client identifiers.
- Active credential records.
- HMAC signatures.
- Timestamp validation.
- Nonce verification.

A missing, revoked or invalid credential results in rejection.

### 6.2 Authorization

Authorization evaluates the permissions associated with an authenticated client.

The system uses scopes such as:

| Scope | Permission |
|---|---|
| `payments:create` | Create payments |
| `payments:read` | Read payment information |
| `analytics:read` | Access analytics |
| `admin:security` | Manage security configuration |

A client holding `payments:read` cannot automatically create payments.

This follows the principle of least privilege.

### 6.3 Timestamp validation

Timestamps limit the period during which signed requests remain acceptable.

The example uses a five-minute tolerance.

Requests outside the permitted interval are rejected.

Production systems should synchronize clocks across infrastructure and use a consistent timestamp policy.

---

## 7. Replay Attack Prevention

A replay attack occurs when an attacker captures a previously valid request and submits it again.

A valid signature alone does not prevent replay.

The implementations combine:

- Signed timestamps.
- Unique nonces.
- Nonce expiration.
- Duplicate detection.

The nonce is associated with the authenticated client.

A repeated nonce is rejected even when its original request had a valid signature.

The database uses a unique constraint on:

`(client_id, nonce_hash)`

This provides a concurrency-safe duplicate check.

Expired nonce records can be removed through scheduled retention jobs.

In a distributed deployment, replay records must be stored in a shared system rather than independent application memory.

---

## 8. Idempotency

Idempotency prevents duplicate business operations when clients retry requests.

This is particularly important for:

- Payment processing.
- Order creation.
- Account operations.
- External service integrations.
- Network timeout recovery.

### 8.1 Idempotency mechanism

A client supplies an idempotency key.

The system associates the key with a fingerprint of the original request.

The processing rules are:

| Situation | Expected behavior |
|---|---|
| New key | Execute operation |
| Same key, same payload | Return original result |
| Same key, different payload | Reject with conflict |
| Expired key | Permit processing according to retention policy |
| Concurrent duplicate | Allow only one operation to execute |

The JavaScript implementation stores the operation promise before awaiting completion. This prevents simultaneous duplicate requests from initiating separate operations within the same process.

The Python implementation protects its in-memory operation store using a lock.

The Java implementation uses synchronized access to its operation registry.

The SQL implementation uses a unique constraint and transactional row locking.

### 8.2 Idempotency and replay protection are different

Replay protection detects repeated signed requests.

Idempotency controls duplicate business operations.

A retry can legitimately use a new nonce while retaining the same idempotency key.

Therefore, the two mechanisms must be maintained separately.

---

## 9. API Abuse Prevention

### 9.1 Abuse indicators

The implementations detect suspicious behavior using:

- Repeated authentication failures.
- Repeated invalid signatures.
- Repeated nonce submissions.
- Excessive request volume.
- Suspicious source IP activity.
- Requests from blocked identities.

### 9.2 Threshold-based blocking

The example uses a configurable failure threshold.

When the threshold is reached, the identity is blocked for a configured duration.

The blocking mechanism supports both client identities and source IP addresses.

A production implementation should distinguish between:

- Temporary rate-limit rejection.
- Repeated authentication failure.
- Confirmed credential compromise.
- Malicious automation.
- Distributed denial-of-service activity.

A threshold alone does not establish malicious intent.

False positives should be considered when designing blocking policies.

### 9.3 Incident severity

The PostgreSQL implementation supports four incident classifications:

- LOW
- MEDIUM
- HIGH
- CRITICAL

Security incidents include their source address, failure count, detection time and blocking period.

Incident resolution is tracked independently from the original detection event.

---

## 10. Security Auditing

Audit records provide evidence of security-relevant activity.

The implementations record events such as:

- Successful authentication.
- Authentication failure.
- Authorization failure.
- Rate-limit rejection.
- Invalid input.
- Replay detection.
- Credential rotation.
- Credential revocation.
- Abuse detection.
- Request acceptance.
- Request rejection.

The PostgreSQL `security_audit` table supports structured JSONB metadata and indexed event retrieval.

Audit records should not contain:

- Raw API keys.
- Passwords.
- Secret values.
- Authorization headers.
- Unredacted payment information.
- Sensitive personal information.

Production audit infrastructure should use access restrictions, retention policies, integrity controls and centralized monitoring.

The Python implementation writes JSON Lines audit events to a local file and the JavaScript implementation publishes structured events through an event emitter.

---

## 11. Python Implementation

The Python program models the complete request-processing workflow.

### Main components

| Class | Responsibility |
|---|---|
| `SecurityConfig` | Immutable security configuration |
| `SecretVault` | Client credential lifecycle |
| `RequestSigner` | HMAC request signing |
| `SlidingWindowRateLimiter` | Timestamp-based quota enforcement |
| `ReplayProtection` | Nonce validation |
| `InputValidator` | Request contract enforcement |
| `AbuseDetector` | Threshold-based blocking |
| `IdempotencyStore` | Duplicate business-operation prevention |
| `SecurityAudit` | Structured event recording |
| `APISecurityGateway` | Central security pipeline |

### Important implementation decisions

- Dataclasses represent request and response structures.
- Enums represent request outcomes.
- Dictionaries provide indexed in-memory state.
- Deques support sliding-window processing.
- Locks protect shared state.
- `hmac.compare_digest` performs signature comparison.
- The standard `unittest` framework tests important security conditions.

The executable tests cover successful authentication, tampering, replay, idempotency, rate limiting and secret rotation.

The implementation is appropriate for a single-process simulation. Distributed production deployments require shared state.

---

## 12. JavaScript Implementation

The JavaScript program provides an asynchronous, event-driven security architecture.

### Main components

| Class | Responsibility |
|---|---|
| `SecretVault` | Credential management |
| `RequestSigner` | HMAC signature operations |
| `SlidingWindowLimiter` | Request quotas |
| `ReplayGuard` | Duplicate nonce detection |
| `AbuseDetector` | Client and IP blocking |
| `RequestValidator` | JSON contract validation |
| `IdempotencyManager` | Promise-based duplicate suppression |
| `SecurityEventBus` | Security event publication |
| `APISecurityEngine` | Security decision pipeline |

### Distinct engineering decisions

The JavaScript implementation uses:

- Private class fields.
- Maps for indexed state.
- Sets for permissions.
- Promises for asynchronous processing.
- EventEmitter for security notifications.
- Node.js cryptographic functions.
- The built-in HTTP server.

The `--server` option starts an HTTP service bound to localhost.

The demonstration mode executes sample payment requests without requiring an HTTP client.

The HTTP server demonstrates request parsing and security middleware, but production deployment requires HTTPS termination, distributed rate limiting, persistent replay storage and a durable idempotency store.

---

## 13. C++17 Implementation

The C++ implementation focuses on repository-independent API governance and deterministic security policy evaluation.

It models security decisions using explicit domain types and STL containers.

### Main components

| Component | Responsibility |
|---|---|
| `APIClient` | Client identity and permissions |
| `APIRequest` | Request representation |
| `SecurityPolicy` | Security configuration |
| `CredentialStore` | Credential registration and lifecycle |
| `SlidingWindowLimiter` | Client and IP quotas |
| `ReplayGuard` | Nonce uniqueness |
| `AbuseDetector` | Temporary blocking |
| `RequestValidator` | Request contract enforcement |
| `APISecurityEngine` | Security decision engine |

### Decision model

The engine produces explicit outcomes:

- ALLOWED
- UNAUTHORIZED
- FORBIDDEN
- RATE_LIMITED
- INVALID_INPUT
- REPLAY_DETECTED
- ABUSE_BLOCKED
- CAPACITY_EXCEEDED

This makes security failures distinguishable rather than representing every rejection with a generic Boolean value.

### Cryptographic limitation

The C++ program deliberately models the signature-verification boundary rather than implementing cryptographic HMAC.

It compares supplied signature-related state and a secret fingerprint to demonstrate the policy workflow.

This is not production-grade cryptographic verification.

A production implementation must use a maintained cryptographic library and perform actual HMAC-SHA256 computation with constant-time comparison.

---

## 14. Java 17 Implementation

The Java implementation models an enterprise-oriented API security service.

### Main components

| Component | Responsibility |
|---|---|
| `SecurityPolicy` | Immutable policy configuration |
| `APIPrincipal` | Client permissions and credential state |
| `APIRequest` | Immutable request representation |
| `SecurityEvent` | Audit event representation |
| `CredentialManager` | Credential lifecycle |
| `RequestAuthenticator` | HMAC authentication |
| `RateLimiter` | Generic rate-limiting service |
| `ReplayProtection` | Nonce tracking |
| `AbusePrevention` | Failure threshold enforcement |
| `RequestValidator` | Contract validation |
| `IdempotencyService` | Operation deduplication |
| `APISecurityService` | Enterprise security orchestration |

### Java-specific design decisions

The implementation uses:

- Java records for immutable domain data.
- Enums for security states.
- Generics for reusable rate limiting.
- ConcurrentHashMap for shared registries.
- AtomicInteger for concurrent counters.
- Synchronized operations for critical state transitions.
- `MessageDigest` and `Mac` for cryptographic operations.
- `SecureRandom` for secret generation.
- Immutable audit snapshots.

The credential manager provides secret rotation and revocation.

The security service separates policy evaluation from business operation processing.

The sample tests use assertions and explicit failure checks.

The in-memory implementation demonstrates enterprise domain modeling but does not replace persistent distributed infrastructure.

---

## 15. PostgreSQL Implementation

The database implementation models the relational foundation of an API security platform.

### 15.1 Main relational entities

| Table | Purpose |
|---|---|
| `api_clients` | Registered API consumers |
| `api_credentials` | Credential versions and status |
| `api_scopes` | Permission definitions |
| `client_scopes` | Client-to-scope assignments |
| `security_policies` | Configurable security rules |
| `api_endpoints` | Registered endpoint definitions |
| `api_requests` | Request processing records |
| `rate_limit_counters` | Atomic request counters |
| `request_nonces` | Replay-protection records |
| `idempotency_records` | Duplicate-operation tracking |
| `ip_access_rules` | IP allow and deny policies |
| `abuse_incidents` | Security incident records |
| `security_audit` | Structured audit history |

### 15.2 Database integrity

The schema uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Partial indexes.
- JSONB validation.
- GIN indexing.
- GiST indexing.
- Transactional procedures.
- State-transition triggers.

These mechanisms prevent invalid relational states and improve data retrieval.

### 15.3 Rate-limit concurrency

The `consume_rate_limit` function uses an atomic insert-or-update operation.

The unique constraint identifies the combination of:

- Identity type.
- Identity value.
- Security policy.
- Window start time.

Concurrent requests update the same counter through PostgreSQL conflict handling.

The database example implements fixed-window accounting, not a complete distributed sliding-window algorithm.

### 15.4 Request state transitions

The database enforces permitted transitions:

`RECEIVED → AUTHENTICATED → AUTHORIZED → ACCEPTED → COMPLETED`

Rejection and rate-limiting states are also supported.

The transition trigger prevents invalid state changes.

The audit trigger records status changes independently of application logging.

### 15.5 Transactional operations

Secret rotation and revocation are implemented through PostgreSQL procedures.

The rotation procedure changes the old credential and inserts the replacement inside the same transaction.

If the operation fails, the transaction can be rolled back without leaving a partially rotated credential.

### 15.6 Reporting

The database includes:

- API client security overview.
- Security incident reporting.
- Request-status aggregation.
- Rate-limit aggregation using a CTE.
- Credential eligibility checks.
- Scope-based authorization queries.
- Input validation queries.
- IP access evaluation.

These queries support operational security reviews and incident investigation.

---

## 16. Relationship Between the Five Implementations

| Security capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Client registration | Yes | Yes | Yes | Yes | Yes |
| Secret rotation | Yes | Yes | Yes | Yes | Yes |
| Secret revocation | Yes | Yes | Yes | Yes | Yes |
| HMAC verification | Yes | Yes | No, modeled boundary | Yes | External layer |
| Sliding-window limiting | Yes | Yes | Yes | Yes | No, fixed-window procedure |
| Input validation | Yes | Yes | Yes | Yes | Yes |
| Replay protection | Yes | Yes | Yes | Yes | Yes |
| Abuse detection | Yes | Yes | Yes | Yes | Incident records |
| Scope authorization | Yes | Yes | Yes | Yes | Yes |
| Idempotency | Yes | Yes | Limited duplicate tracking | Yes | Yes |
| Audit logging | Yes | Yes | Yes | Yes | Yes |
| Persistent storage | File audit only | No | No | No | Yes |

The five implementations are complementary models, not interchangeable production components.

Python emphasizes workflow simulation and testing.

JavaScript emphasizes asynchronous request processing and event-driven security events.

C++ emphasizes explicit policy decisions and efficient in-memory state.

Java emphasizes enterprise domain types, service boundaries and concurrent processing.

PostgreSQL provides persistent records, integrity constraints, transactional operations and reporting.

---

## 17. Failure Conditions and Edge Cases

The system considers the following conditions:

| Failure condition | Expected security behavior |
|---|---|
| Unknown API client | Reject authentication |
| Revoked credential | Reject authentication |
| Expired timestamp | Reject request |
| Invalid signature | Reject authentication |
| Duplicate nonce | Reject replay |
| Missing permission | Reject authorization |
| Oversized request | Reject input |
| Malformed JSON | Reject input |
| Unexpected field | Reject input |
| Invalid numeric amount | Reject input |
| Excessive request frequency | Apply rate limit |
| Repeated authentication failures | Apply temporary blocking |
| Blocked IP address | Reject traffic |
| Duplicate idempotency key | Return existing result |
| Same key with different payload | Return conflict |
| Maximum concurrency reached | Reject or defer processing |
| Expired idempotency record | Apply retention policy |
| Secret rotation failure | Roll back transaction |
| Audit storage failure | Raise an operational security alert |

A production system must explicitly decide whether failure of a security dependency causes the request to fail closed or whether a narrowly defined fallback is permitted.

Authentication, authorization and replay protection should normally fail closed.

---

## 18. Performance and Complexity

Let:

- \(n\) represent the number of tracked requests in a rate-limit window.
- \(m\) represent the number of stored nonce records.
- \(c\) represent the number of registered API clients.

| Operation | Typical complexity |
|---|---|
| Hash-based client lookup | Expected \(O(1)\) |
| Scope lookup in a hash set | Expected \(O(1)\) |
| Deque-based rate-limit insertion | Amortized \(O(1)\) |
| Expiration cleanup | \(O(n)\) for the affected collection |
| In-memory nonce lookup | Expected \(O(1)\) |
| Input validation | \(O(b)\), where \(b\) is input size |
| HMAC calculation | \(O(b)\) |
| Idempotency lookup | Expected \(O(1)\) |
| Indexed database client retrieval | Depends on index selectivity |
| Database aggregation | Depends on records scanned and execution plan |

### Performance considerations

- Keep request body limits small and endpoint-specific.
- Avoid scanning all nonce records on every request in high-volume deployments.
- Apply TTL-based cleanup.
- Use indexed persistent lookups.
- Use bounded in-memory caches.
- Separate client quotas from IP quotas.
- Avoid excessive audit writes on latency-sensitive paths.
- Use database connection pooling.
- Partition high-volume audit and request tables when justified.
- Monitor lock contention and storage growth.

The simple in-memory examples prioritize clarity. Their cleanup algorithms and global synchronization strategies require optimization at high traffic volumes.

---

## 19. Production Security Considerations

The demonstration systems should be extended with the following controls before deployment.

### Transport and network security

- Require HTTPS.
- Enforce modern TLS configurations.
- Restrict administrative network access.
- Validate trusted reverse-proxy headers.
- Protect internal service communication.
- Apply network segmentation.

### Authentication and authorization

- Use short-lived credentials where possible.
- Apply least-privilege scopes.
- Rotate compromised credentials immediately.
- Restrict administrative operations.
- Use stronger service identity mechanisms where appropriate.
- Avoid sharing credentials between environments.

### Traffic management

- Use distributed rate-limit storage.
- Apply endpoint-specific quotas.
- Enforce request concurrency limits.
- Apply timeout and connection limits.
- Use gateway-level denial-of-service protection.

### Data protection

- Never log raw secrets.
- Encrypt sensitive stored data.
- Apply database least privilege.
- Use parameterized SQL.
- Validate content types and request schemas.
- Restrict access to audit information.

### Operational security

- Monitor authentication failure rates.
- Alert on credential rotation and revocation.
- Track unusual IP and client behavior.
- Monitor rate-limit rejection patterns.
- Test recovery from secret-store failures.
- Establish incident response and credential-compromise procedures.

### Distributed deployment

An in-memory nonce store, rate limiter or idempotency registry cannot guarantee consistency across multiple independently running application instances.

Production deployment requires shared, appropriately protected state and atomic operations.

---

## 20. Important Implementation Limitations

The examples are executable learning models rather than complete internet-facing payment platforms.

Specific limitations include:

1. Python uses an in-memory credential vault and idempotency store.
2. JavaScript uses process-local security state.
3. C++ models signature verification without implementing actual cryptography.
4. Java uses an in-memory security registry.
5. PostgreSQL stores credential fingerprints but does not independently perform HMAC request authentication.
6. The SQL rate-limit procedure uses fixed windows.
7. The HTTP server example does not configure TLS.
8. Persistent distributed replay protection is not implemented in the application examples.
9. The payment operation is simulated and does not transfer funds.
10. A production secrets manager, durable transaction processor and distributed monitoring system are outside the implementation scope.

These boundaries are important because API security depends on coordinated controls across application code, infrastructure, databases and operational processes.
