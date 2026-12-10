# Web Security: Application Security and HTTP Protection

## 1. Security Architecture

Web security protects applications, their users, their data, and the communication between browsers and servers.

This implementation covers six important security areas:

| Security area | Primary objective | Main protection |
|---|---|---|
| Cross-Site Scripting (XSS) | Prevent execution of untrusted content | Context-aware output encoding and CSP |
| Cross-Site Request Forgery (CSRF) | Prevent unauthorized authenticated actions | CSRF tokens and cookie controls |
| SQL Injection | Prevent manipulation of database queries | Parameterized SQL and least privilege |
| Cross-Origin Resource Sharing (CORS) | Control browser cross-origin access | Explicit origin allowlists |
| Clickjacking | Prevent unauthorized interface embedding | Frame restrictions |
| Security Headers | Establish browser-enforced security policies | HTTP response headers |

These mechanisms address different attack surfaces. They should operate together rather than being treated as interchangeable controls.

## 2. Cross-Site Scripting (XSS)

### 2.1 Definition

Cross-Site Scripting occurs when an application causes untrusted content to execute as browser-interpreted code.

An attacker may submit content through:

- Comment fields
- Search parameters
- Profile descriptions
- Form submissions
- URL parameters
- Stored user-generated content

XSS can expose sensitive information, modify page content, perform unauthorized actions through an authenticated browser, or redirect users.

### 2.2 Types of XSS

| Type | Mechanism | Example |
|---|---|---|
| Stored XSS | Malicious content is saved and later displayed | A stored comment |
| Reflected XSS | Input is returned immediately in a response | A search result |
| DOM-based XSS | Client-side JavaScript inserts unsafe data into the document | Unsafe use of `innerHTML` |

Stored XSS can affect multiple users because the malicious content remains in the application.

DOM-based XSS is particularly dependent on how client-side code processes browser-controlled data.

### 2.3 Output Encoding

The Python, JavaScript, C++, and Java implementations provide HTML escaping.

Characters such as:

- `<`
- `>`
- `&`
- `"`
- `'`

are converted into safe HTML representations.

For example, a submitted script element becomes text rather than an executable HTML element.

Output encoding must match the destination context. HTML text, HTML attributes, JavaScript strings, CSS, and URLs require different handling.

HTML escaping alone is not a universal sanitizer.

### 2.4 Content Security Policy

Content Security Policy (CSP) establishes restrictions on browser resource execution.

The implementations configure directives such as:

| Directive | Purpose |
|---|---|
| `default-src` | Default resource loading policy |
| `script-src` | Permitted JavaScript sources |
| `style-src` | Permitted stylesheet sources |
| `img-src` | Permitted image sources |
| `object-src` | Restricts embedded objects |
| `base-uri` | Controls document base URLs |
| `form-action` | Restricts form submission destinations |
| `frame-ancestors` | Restricts which origins may embed a page |

A restrictive CSP reduces the consequences of some injection vulnerabilities.

It does not replace secure output encoding.

Production CSP policies should be tested against actual application dependencies. Nonces or hashes can be used when controlled inline scripts are necessary.

## 3. Cross-Site Request Forgery (CSRF)

### 3.1 Definition

CSRF is an attack in which an attacker causes a victim's authenticated browser to submit an unintended request to an application.

The attack is especially relevant when authentication depends on automatically attached browser cookies.

For example, an attacker may attempt to cause a logged-in user to submit an unauthorized account modification request.

### 3.2 Request Authentication

The implementations model the following request relationship:

    Browser
       |
       | Session cookie
       | CSRF token
       v
    Application server
       |
       | Validate session
       | Validate token
       v
    Authorized operation

The session identifies the authenticated user.

The CSRF token establishes that the request contains an application-issued value that an unrelated attacking website should not be able to obtain under the application's security model.

### 3.3 Synchronizer Token Pattern

The Python, JavaScript, and Java implementations generate cryptographically random session and CSRF values.

A state-changing request must provide:

- A valid session
- A corresponding CSRF token
- A session that has not expired
- A valid authorization context

Token comparisons use constant-time comparison functions where supported.

The C++ implementation demonstrates token verification but does not provide a cryptographically secure random-token generation system. Production C++ systems should use a maintained cryptographic library.

### 3.4 Additional CSRF Controls

| Control | Purpose |
|---|---|
| Synchronizer token | Verifies request-specific authorization |
| SameSite cookies | Restricts certain cross-site cookie transmissions |
| Secure cookie | Restricts cookie transmission to HTTPS |
| HttpOnly cookie | Prevents JavaScript access to the session cookie |
| Origin validation | Checks the initiating origin where appropriate |
| Referer validation | Provides an additional origin-related signal |

A production session cookie should normally use `Secure`, `HttpOnly`, and an appropriate `SameSite` setting.

GET requests should not perform state-changing operations.

CSRF tokens are not substitutes for authorization checks.

## 4. SQL Injection

### 4.1 Definition

SQL Injection occurs when untrusted input changes the intended structure or meaning of a database query.

An unsafe application may combine user input with SQL statements using string concatenation.

This can alter filtering conditions, expose records, or modify database contents.

### 4.2 Parameterized Queries

The implementations demonstrate parameterized query construction.

The conceptual query is:

`SELECT id, username, email FROM users WHERE username = ?`

The username is supplied separately as a parameter.

The database driver handles the separation between query structure and input values.

### 4.3 Important Distinctions

| Mechanism | Security function |
|---|---|
| Parameterized queries | Separate SQL instructions from input values |
| Input validation | Reject values outside expected formats |
| Database constraints | Maintain data integrity |
| Least privilege | Limit damage from compromised application operations |
| Error handling | Prevent database implementation details from leaking |

Input validation does not replace parameterized queries.

Parameterized queries protect values, but identifiers such as table names and column names generally require controlled allowlists when dynamic selection is necessary.

The Python implementation uses SQLite and executes parameterized database operations.

The JavaScript and Java implementations demonstrate parameter separation using in-memory repositories and query definitions. Their examples illustrate the application-side pattern rather than providing a live SQL driver.

The C++ implementation models parameter binding. It does not execute database statements.

### 4.4 Database Security

Production applications should:

- Use separate database accounts for different application responsibilities.
- Avoid database superuser credentials.
- Restrict table and schema permissions.
- Keep credentials outside source repositories.
- Encrypt database connections.
- Record security-relevant failures without logging passwords or authentication tokens.

## 5. Cross-Origin Resource Sharing (CORS)

### 5.1 Definition

CORS is a browser-enforced mechanism that determines whether JavaScript executing on one origin can access resources from another origin.

An origin consists of:

`scheme + hostname + port`

For example:

`https://app.example.com`

and

`https://admin.example.com`

are different origins.

### 5.2 Same-Origin Policy

The Same-Origin Policy is a browser security restriction that limits cross-origin access.

CORS provides a controlled mechanism for servers to authorize certain cross-origin browser requests.

CORS does not prevent every form of cross-origin communication.

It does not replace authentication, authorization, or CSRF protection.

### 5.3 CORS Headers

| Header | Function |
|---|---|
| `Access-Control-Allow-Origin` | Identifies an authorized origin |
| `Access-Control-Allow-Methods` | Lists permitted methods |
| `Access-Control-Allow-Headers` | Lists permitted request headers |
| `Access-Control-Allow-Credentials` | Indicates whether credentials are permitted |
| `Access-Control-Max-Age` | Controls preflight result caching |
| `Vary: Origin` | Supports correct caching of origin-dependent responses |

### 5.4 Preflight Requests

Some cross-origin requests require a browser-generated OPTIONS preflight request.

The browser checks whether the server permits the requested method and headers.

The server responds with appropriate CORS headers.

The browser then decides whether the actual request may proceed.

Credentialed CORS responses must use an explicit allowed origin. A wildcard origin cannot be combined with credential authorization.

The implementations use explicit HTTPS origin allowlists.

Origin comparisons must use parsed and normalized origin values, not substring matching.

CORS is not an authorization boundary against non-browser clients.

## 6. Clickjacking

### 6.1 Definition

Clickjacking is an interface-manipulation attack in which an application is embedded or visually obscured so that users interact with an unintended interface element.

A victim may believe they are clicking one control while interacting with another page layered above or below it.

### 6.2 Protection Mechanisms

The implementations configure two important controls.

| Header or directive | Function |
|---|---|
| `X-Frame-Options: DENY` | Prevents framing in browsers supporting the header |
| `frame-ancestors 'none'` | Prevents any origin from embedding the protected page through CSP |

`frame-ancestors` provides more flexible framing control than the older X-Frame-Options mechanism.

The two controls are configured consistently.

Applications that intentionally support embedding should use a narrowly defined framing allowlist instead of disabling protection globally.

## 7. HTTP Security Headers

Security headers communicate browser-enforced restrictions through HTTP responses.

They provide protection at the application delivery layer.

### 7.1 Header Reference

| Header | Security purpose |
|---|---|
| `Strict-Transport-Security` | Enforces HTTPS for supporting browsers |
| `Content-Security-Policy` | Restricts resource loading and execution |
| `X-Content-Type-Options` | Prevents MIME-type sniffing |
| `X-Frame-Options` | Restricts page framing |
| `Referrer-Policy` | Controls referrer information |
| `Permissions-Policy` | Restricts browser capabilities |
| `Cross-Origin-Opener-Policy` | Controls cross-origin opener relationships |
| `Cross-Origin-Resource-Policy` | Controls cross-origin resource embedding |
| `Cache-Control` | Controls caching behavior |

### 7.2 HSTS

The Strict-Transport-Security header instructs supporting browsers to use HTTPS for future connections to the protected host.

The configuration:

`max-age=31536000; includeSubDomains`

specifies a one-year policy period and extends the policy to subdomains.

HSTS should only be deployed when the affected hosts support HTTPS correctly.

### 7.3 MIME-Type Protection

`X-Content-Type-Options: nosniff` instructs browsers not to reinterpret certain responses using inferred content types.

The server must still send correct Content-Type values.

### 7.4 Referrer Policy

Referrer-Policy controls how much referring-page information is included in subsequent requests.

The implementation uses:

`strict-origin-when-cross-origin`

This preserves more information for same-origin requests while reducing information disclosed to other origins.

### 7.5 Permissions Policy

Permissions Policy restricts access to selected browser capabilities.

The sample configuration disables camera, microphone, and geolocation access.

Applications should enable only capabilities required by their functionality.

## 8. Implementation Architecture

The five source files provide different engineering perspectives on the same security domain.

| File | Engineering perspective | Main implementation |
|---|---|---|
| Python | Security simulation | Security engine, sessions, SQLite, validation, tests |
| JavaScript | Event-driven application security | Node.js HTTP server, middleware, policy evaluation |
| C++17 | Policy evaluation | Request decisions, domain types, validation, security engine |
| Java 17 | Enterprise application architecture | Immutable configuration, services, records, concurrent sessions, auditing |
| PostgreSQL | Persistent security management | Relational policies, sessions, requests, events, findings, reporting |

### 8.1 Python

The Python implementation uses separate classes for each security mechanism.

`WebSecurityEngine` coordinates the controls.

`UserRepository` demonstrates executable parameterized SQLite queries.

`CSRFProtection` manages session state and token verification.

The test suite checks valid operations, malicious input, invalid origins, expired sessions, and missing security conditions.

### 8.2 JavaScript

The JavaScript implementation provides an executable Node.js HTTP server.

Its main components are:

- `SecurityEventBus`
- `XSSProtection`
- `CSRFProtection`
- `ParameterizedQueryEngine`
- `CORSPolicy`
- `SecurityHeaders`
- `RequestSecurityMiddleware`

The middleware evaluates requests before route processing.

The HTTP server exposes health, user lookup, and comment endpoints.

Start the server using the `--server` argument.

The JavaScript database example is an in-memory model. It does not provide persistent database storage.

### 8.3 C++17

The C++ implementation emphasizes domain modeling and deterministic policy decisions.

Its main structures include:

- `Request`
- `SecurityPolicy`
- `SecurityResult`
- `SecurityEvent`
- `Session`
- `SafeQuery`

The `SecurityEngine` evaluates requests against configured security rules.

The program demonstrates policy enforcement and event reporting without external libraries.

### 8.4 Java 17

The Java implementation separates enterprise responsibilities into service classes.

Its architecture includes:

- `SecurityConfiguration`
- `InputValidator`
- `SessionService`
- `UserRepository`
- `CORSPolicy`
- `ClickjackingPolicy`
- `SecurityHeaderPolicy`
- `AuditService`
- `SecurityEvaluationService`

Records represent immutable domain data.

Concurrent collections support session and repository operations.

The audit service maintains a separate record of security decisions.

The implementation demonstrates an application architecture rather than a production servlet container.

### 8.5 PostgreSQL

The SQL implementation provides persistent relational structures.

Its schema contains:

| Table | Responsibility |
|---|---|
| `security_users` | User identity records |
| `applications` | Registered applications |
| `cors_origins` | Authorized cross-origin sources |
| `security_policies` | Application security configurations |
| `security_header_policies` | HTTP header policies |
| `user_sessions` | Session lifecycle and CSRF token hashes |
| `security_requests` | Request metadata |
| `security_events` | Security decisions and audit events |
| `sql_security_audits` | Query parameterization audit records |
| `security_findings` | Security findings and remediation status |

Database functions evaluate sessions and CORS eligibility.

The request evaluation function applies configured checks and records decisions.

Triggers protect event immutability and maintain finding-resolution timestamps.

Views support security posture analysis and event reporting.

The schema stores CSRF token hashes. Token generation and cryptographic verification remain application responsibilities.

## 9. Integrated Request Lifecycle

The security controls participate in a common request-processing workflow.

    Browser
       |
       v
    HTTPS connection
       |
       v
    HTTP request received
       |
       v
    Input size and format validation
       |
       v
    Origin and CORS evaluation
       |
       v
    Session authentication
       |
       v
    CSRF verification for state-changing requests
       |
       v
    Authorization
       |
       v
    Parameterized database operation
       |
       v
    Context-aware output encoding
       |
       v
    Security headers added
       |
       v
    HTTP response
       |
       v
    Security audit

The workflow represents a logical processing sequence. Actual implementations may distribute these responsibilities across reverse proxies, gateways, application middleware, service layers, and database connections.

## 10. Security Failure Conditions

| Failure condition | Security consequence | Appropriate response |
|---|---|---|
| Unescaped user content | XSS | Context-aware output encoding |
| Missing CSRF token | Unauthorized state-changing request | Reject request |
| Expired session | Invalid authentication context | Reauthenticate |
| Dynamic SQL concatenation | SQL injection | Parameter binding |
| Unauthorized CORS origin | Unauthorized browser resource access | Reject CORS authorization |
| Missing frame restrictions | Clickjacking exposure | Configure CSP frame restrictions |
| Missing CSP | Reduced browser-side execution restrictions | Configure and test CSP |
| Missing HTTPS enforcement | Transport interception exposure | Enforce HTTPS and deploy HSTS |
| Oversized request | Resource exhaustion | Apply request limits |
| Sensitive error messages | Information disclosure | Return controlled errors |

## 11. Validation and Testing

The implementations include executable tests for important security conditions.

| Test | Expected result |
|---|---|
| HTML script input | Rendered as text |
| SQL injection-style username | No unintended records returned |
| Valid CSRF token | Accepted |
| Invalid CSRF token | Rejected |
| Expired session | Rejected |
| Authorized CORS origin | Accepted |
| Unauthorized CORS origin | Rejected |
| Invalid numeric identifier | Rejected |
| Oversized input | Rejected |
| Missing frame protection | Identified through header checks |

Passing these tests verifies the implemented examples, not the security of an entire production application.

## 12. Performance and Operational Considerations

### Request Processing

Security checks should be placed at appropriate middleware or gateway boundaries.

Repeated expensive validation can affect request latency. Parsed configuration and immutable policy objects can be reused where appropriate.

### Session Storage

The Python, JavaScript, and Java examples use in-memory session storage.

This is suitable for demonstrations but not distributed production deployments.

Production systems require controlled session expiration, revocation, secure storage, and synchronization across application instances.

### Database Performance

The PostgreSQL implementation creates indexes for:

- Application and request timestamps
- Security event classifications
- Blocked security events
- Session expiration
- CORS origin lookups
- Open security findings

Indexes improve selected retrieval operations but add write and storage overhead.

### Audit Retention

Security events can grow rapidly.

Production environments require:

- Defined retention periods
- Access restrictions
- Log integrity controls
- Archival procedures
- Monitoring and alerting
- Protection against sensitive-data leakage

Authentication secrets, passwords, session identifiers, and CSRF tokens should not appear in ordinary application logs.

## 13. Implementation Limitations

The implementations are security-learning systems, not complete production security products.

| Area | Implementation boundary |
|---|---|
| XSS | Demonstrates HTML output encoding, not a complete browser sanitization system |
| CSRF | Demonstrates token verification, not complete browser cookie configuration |
| SQL injection | Python executes SQLite queries; other languages demonstrate query separation |
| CORS | Demonstrates application policy evaluation, not complete browser behavior |
| Clickjacking | Demonstrates response policies rather than real browser interaction testing |
| Security headers | Provides representative configurations requiring application-specific testing |
| Network security | Does not implement TLS termination, certificate management, or network firewall rules |
| Authentication | Does not implement a complete identity provider or password lifecycle |
| Authorization | Does not implement a complete role-based or attribute-based access-control system |

The central engineering distinction is that application input handling, request authentication, database query construction, browser origin restrictions, frame protection, and response-header policies address different security problems. Effective web security requires coordinated implementation and independent verification of each control.
