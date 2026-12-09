# JWT and OAuth 2.0: Identity, Authentication and Authorization Architecture

## 1. System Scope

This project implements an identity and authorization architecture based on JSON Web Tokens (JWT) and OAuth 2.0.

It examines the relationship between authentication, delegated authorization, token issuance, token validation, session continuity and federated identity.

The implementations represent five complementary engineering perspectives:

| Implementation | Engineering responsibility |
|---|---|
| Python | End-to-end authentication and token lifecycle simulation |
| JavaScript | Asynchronous OAuth processing and event-driven security |
| C++17 | Token eligibility and security-state evaluation |
| Java 17 | Enterprise identity services and strongly typed domain modeling |
| PostgreSQL | Persistent identity, consent, token and audit management |

The system separates the identity provider, OAuth authorization server, resource server and federated identity provider.

## 2. Authentication and Authorization

Authentication establishes the identity of an entity.

Authorization determines whether an authenticated entity has permission to perform a particular operation.

These are separate security decisions.

For example:

- Authentication establishes that a user is employee-2026.
- Authorization establishes whether employee-2026 can read a customer profile.
- OAuth consent establishes whether a client application may act within an approved permission scope.
- Resource-server validation determines whether a presented credential satisfies the API's requirements.

A successful login does not automatically authorize every API operation.

### Principal components

| Component | Responsibility |
|---|---|
| Identity Provider | Authenticates users |
| OAuth Authorization Server | Issues authorization grants and tokens |
| Resource Server | Protects APIs and validates access tokens |
| OAuth Client | Requests delegated access |
| User Agent | Carries the browser-based authorization interaction |
| Federated Identity Provider | Provides an external identity assertion |
| Token Store | Maintains token lifecycle and revocation state |

## 3. JWT Architecture

JSON Web Token is a compact token format used to represent claims between parties.

A signed JWT commonly contains three Base64URL-encoded components:

`header.payload.signature`

### 3.1 Header

The header describes the token type and signing algorithm.

Example:

`{"alg":"HS256","typ":"JWT"}`

Important fields:

| Field | Meaning |
|---|---|
| `alg` | Cryptographic signing algorithm |
| `typ` | Token media type |
| `kid` | Optional key identifier used for key selection |

The algorithm must be selected through trusted server configuration. A verifier must never accept an algorithm merely because an incoming token requests it.

### 3.2 Payload

The payload contains claims.

The project implements these principal claims:

| Claim | Purpose |
|---|---|
| `iss` | Identifies the issuer |
| `sub` | Identifies the subject |
| `aud` | Identifies the intended recipient |
| `iat` | Token issuance time |
| `nbf` | Earliest valid time |
| `exp` | Expiration time |
| `jti` | Unique token identifier |
| `scope` | Granted permissions |

Claims provide identity and authorization context. They are not inherently confidential.

Base64URL encoding does not encrypt a JWT payload. Sensitive information should not be placed in an ordinary signed JWT.

### 3.3 Signature

The signature protects token integrity.

The Python, JavaScript and Java implementations use HMAC-SHA256.

The signing operation is:

`HMAC-SHA256(secret, encoded_header + "." + encoded_payload)`

The verifier independently calculates the expected signature and compares it with the supplied signature.

The comparison must be resistant to timing-based information leakage.

A valid signature establishes that the signed content has not been modified by an entity lacking the signing key. It does not establish that the user remains authorized or that the token has not been revoked.

### 3.4 HS256 and RS256

Two important JWT signing approaches are:

| Characteristic | HS256 | RS256 |
|---|---|---|
| Cryptography | Symmetric | Asymmetric |
| Signing key | Shared secret | Private key |
| Verification key | Same shared secret | Public key |
| Key distribution | Secret must be shared | Public key can be distributed |
| Common application | Controlled internal systems | Distributed identity architecture |

HS256 is implemented in the Python, JavaScript and Java source files.

The C++ implementation deliberately defines a cryptographic verification interface rather than introducing an unreviewed cryptographic implementation. Its demonstration verifier is not suitable for production.

## 4. Access Tokens

An access token represents authorization to access a protected resource.

The resource server receives the credential through the HTTP Authorization header:

`Authorization: Bearer <access-token>`

The project uses a 15-minute access-token lifetime.

The resource server performs the following checks:

1. Token structure.
2. Supported token algorithm.
3. Cryptographic signature.
4. Issuer.
5. Audience.
6. Issuance time.
7. Not-before time.
8. Expiration.
9. Subject and token identifier.
10. Required permissions.

### Audience validation

The audience identifies the intended recipient.

A token issued for one API must not automatically be accepted by another API.

For example:

- `enterprise-web` may receive a token intended for its associated resource server.
- `payments-api` must not accept that token merely because its signature is valid.

Audience restrictions reduce the risk of token substitution across services.

### Scope validation

Scopes describe delegated permissions.

Examples:

| Scope | Permission |
|---|---|
| `profile:read` | Read profile information |
| `profile:write` | Update profile information |
| `orders:read` | Read orders |
| `orders:write` | Create or update orders |
| `admin:write` | Perform privileged administrative operations |

A valid access token without the required scope must not authorize the protected operation.

## 5. Refresh Tokens

Refresh tokens support continued access without requiring the user to authenticate repeatedly.

They are different from access tokens.

| Property | Access Token | Refresh Token |
|---|---|---|
| Purpose | Access protected resources | Obtain new access tokens |
| Lifetime | Short | Longer |
| Destination | Resource server | Authorization server |
| Format | JWT in this implementation | Opaque random credential |
| API authorization | Yes | No |
| Storage | Client-controlled secure storage | Secure client storage and server-side lifecycle record |
| Rotation | Not normally required | Implemented |

The implementations use a seven-day refresh-token lifetime.

### 5.1 Refresh-token rotation

A refresh operation replaces an existing token with a new credential.

The lifecycle is:

`ACTIVE → REVOKED → REPLACED`

The replacement belongs to the same token family.

The previous credential cannot be reused successfully.

### 5.2 Refresh-token replay

Replay occurs when a previously consumed refresh token is presented again.

This may indicate that an attacker has obtained an earlier credential.

The implementations revoke the complete token family when reuse is detected.

Example:

1. User receives refresh token R1.
2. User exchanges R1 for R2.
3. R1 becomes inactive.
4. R1 is presented again.
5. The server detects reuse.
6. The complete refresh-token family is revoked.

This approach limits the continued use of credentials derived from a potentially compromised refresh-token chain.

In a distributed production environment, rotation and replay detection must be implemented using atomic database transactions or equivalent concurrency controls.

## 6. OAuth 2.0 Architecture

OAuth 2.0 is an authorization framework.

It allows an application to obtain limited access to protected resources without receiving the user's primary credentials.

OAuth 2.0 should not be treated as a replacement for user authentication.

Authentication protocols such as OpenID Connect build on OAuth 2.0 to provide standardized identity information.

### 6.1 Authorization Code Flow

The project models the authorization-code grant.

The principal workflow is:

``
User
  |
  v
OAuth Client
  |
  | Authorization Request
  v
Authorization Server
  |
  | User Authentication
  | Consent Decision
  v
Authorization Code
  |
  v
OAuth Client
  |
  | Token Exchange + PKCE Verifier
  v
Authorization Server
  |
  | Access Token + Refresh Token
  v
OAuth Client
  |
  | Bearer Access Token
  v
Resource Server
  |
  v
Protected Resource


The authorization code is a short-lived intermediate credential.

It is not an access token and must not be used to access protected APIs.
6.2 Authorization Request
The authorization request identifies:
- Client ID.
- Redirect URI.
- Requested scopes.
- State value.
- PKCE code challenge.
The authorization server validates the client and redirect URI before accepting the request.

The user must authenticate and approve the requested permissions.
6.3 Authorization Code Exchange
The client exchanges the authorization code at the token endpoint.

The authorization server checks:
- Code existence.
- Code expiration.
- Code consumption state.
- Client identity.
- Redirect URI.
- PKCE verifier.
- Confidential-client authentication, when applicable.
Successful exchange produces access and refresh credentials.

Authorization codes must be single-use.

The Python implementation models code consumption directly. The JavaScript and Java implementations also model the transition, including the need for atomic consumption in persistent systems.
7. PKCE
Proof Key for Code Exchange protects authorization-code flows against code interception.

It is particularly important for public clients such as browser-based and native applications.

PKCE uses two values:
- Code verifier.
- Code challenge.
For the S256 method:

code_challenge = BASE64URL(SHA256(code_verifier))

The authorization request carries the challenge.

The token request carries the original verifier.

The authorization server calculates the challenge again and compares the result.

The verifier must be unpredictable and satisfy the required character and length constraints.

PKCE does not replace redirect URI validation, OAuth state validation, TLS or client authentication where applicable.
State and PKCE are different controls
Mechanism	Security purpose
OAuth state	Correlates authorization requests and responses and helps prevent CSRF
PKCE	Binds authorization-code redemption to the initiating client instance
Client authentication	Establishes the identity of a confidential client
Redirect URI validation	Restricts where authorization responses may be delivered

These controls address different threats and should be implemented together.
8. OAuth Client Types
OAuth clients are classified according to their ability to maintain credentials securely.
Public clients
Public clients cannot reliably protect a client secret.

Examples include:
- Browser-based applications.
- Native mobile applications.
- Desktop applications distributed to end users.
A client secret embedded in a distributed application must not be considered confidential.

PKCE is important for public-client authorization-code flows.
Confidential clients
Confidential clients can protect their credentials within a controlled environment.

Examples include:
- Server-side web applications.
- Backend services.
- Controlled enterprise applications.
The implementations support client-secret verification in the Python, JavaScript and Java examples.

A production deployment should use strong client-secret hashing, secure secret storage and appropriate credential rotation.
9. Social Login and Federated Identity
Social login enables a user to authenticate through an external identity provider.

The project models Google, GitHub and Microsoft as identity providers.

The architecture separates the external identity from the internal application identity.

Example:
External Identity Provider
          |
          | Authentication
          v
External Provider Subject
          |
          v
Federated Identity Registry
          |
          | Identity Mapping
          v
Internal Application User
          |
          v
Application Authorization


9.1 External subject mapping
The provider subject is the stable identifier assigned by the external provider.

The application maintains a mapping between:
- Provider.
- Provider subject.
- Internal user.
Email addresses should not be treated as universally reliable identity keys.

Email ownership can change, and providers may use different verification policies.

The application must validate the external provider's identity response, issuer, audience, signature, expiration and relevant nonce before accepting the authentication result.

The social identity registries in the source files model the mapping and linking rules. They do not implement complete Google, GitHub or Microsoft authentication protocols.
9.2 OAuth versus OpenID Connect
OAuth 2.0 and OpenID Connect have different responsibilities.
Characteristic	OAuth 2.0	OpenID Connect
Primary purpose	Delegated authorization	Authentication and identity
Access token	Core concept	Used for API authorization
ID token	Not defined by core OAuth 2.0	Standardized JWT identity token
User identity	Not standardized by core OAuth 2.0	Standardized identity claims
User information	Application and provider dependent	Defined through OIDC claims and UserInfo

Social login should normally use OpenID Connect or a provider-specific authentication protocol built on OAuth 2.0.

An OAuth access token must not automatically be interpreted as an ID token.
10. Token Lifecycle and State Management
The architecture maintains different lifecycle rules for authorization codes, access tokens and refresh tokens.
Credential	Initial state	Subsequent states
Authorization code	ISSUED	CONSUMED, EXPIRED, DENIED
Access token	ACTIVE	REVOKED, EXPIRED
Refresh token	ACTIVE	REVOKED, EXPIRED
Refresh-token family	ACTIVE	REVOKED

The distinction between individual tokens and token families is important.

Revoking one access token does not necessarily revoke every credential associated with a user session.

Revoking a refresh-token family prevents continued refresh operations through that credential lineage.
11. Python Implementation
The Python implementation provides a complete in-memory security simulation.
Main classes
Class	Responsibility
JWTManager	JWT creation and verification
RefreshTokenManager	Refresh-token lifecycle
OAuthAuthorizationServer	Authorization and token exchange
SocialIdentityRegistry	Federated identity mapping
ResourceServer	API access validation
SecurityTests	Executable security tests

Important implementation decisions
- Uses dataclasses for structured token records.
- Uses Enum for token and provider states.
- Uses dictionaries for indexed token lookup.
- Uses sets for scope membership.
- Uses HMAC-SHA256 for JWT signing.
- Uses SHA-256 to store refresh-token hashes.
- Uses constant-time signature comparison.
- Rejects incorrect audiences and insufficient scopes.
- Detects refresh-token replay.
The test suite covers valid token issuance, signature modification, audience mismatch, scope rejection, refresh rotation, authorization-code reuse and social identity linking.

Run with Python 3.10 or later:

python main.py
12. JavaScript Implementation
The JavaScript implementation adopts an asynchronous and event-driven architecture.
Main classes
Class	Responsibility
JWTService	JWT issuance and verification
OAuthClientRegistry	Client and redirect validation
PKCE	S256 challenge verification
RefreshTokenStore	Refresh-token rotation
OAuthAuthorizationService	Authorization and exchange
SecurityEventBus	Security-event distribution
ResourceServer	Protected-resource access
SocialIdentityRegistry	External identity mapping

Event-driven security
Security events are emitted for significant transitions.

Examples:
- Authorization started.
- Authorization denied.
- Authorization code issued.
- Token exchange completed.
- Refresh token rotated.
- Refresh family revoked.
- Replay detected.
- Social identity linked.
Audit events should contain sufficient information for incident investigation without exposing credentials.

Raw tokens, passwords, authorization codes, PKCE verifiers and client secrets must never be written to ordinary logs.

Run with Node.js 18 or later:

node main.js
13. C++17 Implementation
The C++ program focuses on security-domain modeling and validation boundaries.
Main classes
Class	Responsibility
JWTValidator	Claim and audience validation
SignatureVerifier	Cryptographic verification contract
PKCEVerifier	PKCE verification contract
ClientRegistry	OAuth client policy
RefreshTokenEngine	Token-family state management
OAuthAuthorizationServer	Authorization-code lifecycle
ResourceServer	Permission evaluation
SocialIdentityRegistry	Federated identity mapping
AuditService	Security-event recording

The signature and PKCE demonstration implementations are intentionally non-cryptographic.

The standard C++17 library does not provide a standard JWT or HMAC-SHA256 implementation. A production implementation must replace these demonstration components with a vetted cryptographic provider.

This design separates security policy from cryptographic implementation.

Compile:

g++ -std=c++17 -O2 -Wall -Wextra -pedantic main.cpp -o security_engine

Execute:

./security_engine
14. Java 17 Implementation
The Java implementation uses enterprise-oriented domain types and service boundaries.
Domain types
- JWTClaims
- OAuthClient
- AuthorizationCode
- RefreshToken
- RotationResult
- FederatedIdentity
Java records represent immutable data structures.

Enums restrict lifecycle states to known values.

Concurrent maps support indexed lookup, while a lock protects refresh-token rotation within the in-memory service.

An atomic state transition prevents multiple concurrent exchanges from consuming the same authorization code.

The Java implementation uses the standard Java cryptographic API for HMAC-SHA256 and SHA-256.

Its compact JSON extraction routines are limited to the controlled payload format produced by the example issuer. A production JWT implementation should use a fully compliant JSON parser and a maintained JWT library.

Compile and execute:

javac Main.java

java Main
15. PostgreSQL Database Architecture
The database implementation separates identity, client configuration, authorization and token lifecycle records.
Main relational entities
Table	Responsibility
app_users	Internal user identities
identity_providers	External identity providers
federated_identities	External-to-internal identity mapping
oauth_clients	Registered OAuth clients
oauth_redirect_uris	Approved redirect destinations
oauth_scopes	Permission definitions
client_allowed_scopes	Client-level permission restrictions
user_consents	User permission decisions
oauth_authorization_codes	Authorization-code state
authorization_code_scopes	Requested authorization permissions
access_tokens	Access-token lifecycle metadata
access_token_scopes	Access-token permissions
refresh_token_families	Refresh-session grouping
refresh_tokens	Refresh-token lifecycle
refresh_token_scopes	Refresh-token permissions
security_audit_events	Security activity

Referential integrity
Foreign keys ensure that:
- Tokens refer to registered users.
- Tokens refer to registered clients.
- Consent references valid scopes.
- Federated identities reference existing users and providers.
- Refresh tokens reference valid token families.
- Replacement tokens reference valid predecessor records.
Indexing
The database creates indexes for:
- User and client lookup.
- Active token expiration.
- Refresh-token family lookup.
- Active consent retrieval.
- Authorization-code processing.
- Security-event reporting.
Partial indexes reduce the index size for active-state queries.
Transactional processing
The consume_authorization_code function locks the selected authorization record.

The rotate_refresh_token function locks both the relevant token and its family before performing the lifecycle transition.

The transaction ensures that concurrent operations cannot independently rotate the same active refresh credential.

The database functions manage persistent state. They do not replace application-level JWT signature verification or PKCE cryptographic verification.
Replay detection
The refresh-token family function revokes every active member of a compromised family.

The replay event is recorded in security_audit_events.

The unique active-family index provides an additional integrity constraint.

Execute the SQL script in a PostgreSQL database using:

psql -U postgres -d identity_db -f identity.sql

The script creates the identity schema and its demonstration records.
16. Security Controls and Threat Analysis
Threat	Security control
JWT payload modification	Signature verification
Algorithm substitution	Fixed algorithm policy
Token substitution across APIs	Audience validation
Token expiration misuse	exp and nbf checks
Authorization-code interception	PKCE
Authorization response CSRF	State validation
Redirect manipulation	Exact registered redirect matching
Refresh-token theft	Rotation and replay detection
Unauthorized API operations	Scope enforcement
Social account impersonation	External identity assertion validation
Client credential exposure	Secure secret storage and hashing
Credential disclosure through logs	Sensitive-field exclusion
Concurrent authorization-code exchange	Atomic single-use transition
Concurrent refresh operations	Transactional token rotation

Token revocation limitation
A signed JWT can remain cryptographically valid until its expiration time.

Revoking an access-token database record does not automatically invalidate a self-contained JWT at every resource server.

A resource server must use an appropriate revocation strategy, such as:
- Short access-token lifetimes.
- Token introspection.
- A distributed jti denylist.
- Session-version checks.
- Centralized authorization enforcement.
The appropriate approach depends on latency, availability, scalability and revocation requirements.
17. Performance and Scalability
JWT validation can be performed without a database lookup when the architecture does not require immediate revocation checking.

This makes signature-based access-token verification suitable for distributed resource servers.

Refresh-token processing requires persistent state because rotation, family revocation and replay detection depend on server-side lifecycle information.

Important performance considerations include:
- Indexed token-hash lookups.
- Indexed expiration queries.
- Partial indexes for active records.
- Cached public signing keys in asymmetric architectures.
- Bounded authorization-code lifetimes.
- Efficient scope membership checks.
- Database transactions for credential rotation.
- Partitioning high-volume audit-event tables.
- Controlled audit-event retention.
In a distributed deployment, token-family updates must be coordinated across application instances.

An in-memory map is not a substitute for shared transactional storage.
18. Production Deployment Boundaries
The source implementations demonstrate the security mechanisms and domain relationships, but they are not complete production identity-provider products.

A production deployment requires additional controls.
Area	Production requirement
Signing keys	KMS or HSM integration
Key rotation	Key identifiers and overlapping verification keys
JWT validation	Standards-compliant parser and algorithm policy
Asymmetric signing	RS256 or an appropriately selected modern algorithm
Token transport	TLS
Refresh tokens	Secure persistence and atomic rotation
Browser sessions	Secure, HttpOnly, SameSite cookie policy where applicable
OAuth state	Session-bound, unpredictable values
PKCE	S256
Social authentication	Provider signature, issuer, audience and nonce verification
API authorization	Resource-specific scope and permission checks
Client credentials	Secure secret storage and rotation
Logging	Redaction and restricted audit access
Database	Least-privilege roles, backups and encrypted connections
Distributed services	Shared revocation and session-state infrastructure

Browser-based applications should also account for cross-site scripting, cross-site request forgery, cookie security and the risks of storing bearer credentials in browser-accessible storage.
19. Implementation Limitations
The five implementations have deliberately different technical boundaries.
Implementation	Demonstrated capability	Important limitation
Python	JWT, OAuth, PKCE and refresh rotation	In-memory persistence
JavaScript	Async authorization and event handling	In-memory persistence and single-process execution
C++17	Domain validation and state transitions	Demonstration-only cryptographic interfaces
Java 17	Typed services and cryptographic operations	Simplified JSON parsing and in-memory persistence
PostgreSQL	Relational integrity and transactional lifecycle operations	Application must perform cryptographic verification

The SQL demonstration stores token hashes and lifecycle metadata. It does not construct or validate signed JWTs.

The social identity components demonstrate account mapping rather than complete external-provider authentication.

The examples also do not implement a complete OpenID Connect discovery, ID-token, nonce, UserInfo or logout protocol.

These boundaries are important when distinguishing an educational security engine from an interoperable identity platform.
20. Architectural Distinctions
The following mechanisms must remain separate:
Mechanism	Primary responsibility
JWT	Structured token representation
HMAC or digital signature	Token integrity and issuer authentication
Access token	Authorization to access a resource
Refresh token	Obtaining replacement access credentials
OAuth 2.0	Delegated authorization framework
Authorization code	Temporary authorization grant
PKCE	Authorization-code interception protection
OAuth state	Authorization-request correlation and CSRF protection
OAuth scope	Delegated permission representation
OpenID Connect	Authentication and standardized identity claims
Social login	Federated user authentication experience
Token revocation	Preventing continued acceptance of credentials
Token rotation	Replacing long-lived credentials and detecting reuse

The distinction between these mechanisms is central to a secure identity architecture. A valid JWT signature does not establish current authorization, an OAuth access token is not automatically proof of user authentication, and social login requires validated identity assertions before an internal application account can be trusted.
