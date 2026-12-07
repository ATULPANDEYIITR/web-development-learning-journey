# Enterprise Authentication and Session Management

## 1. System Scope

This project implements an enterprise authentication workflow covering account registration, password hashing, login verification, session management, and browser cookie security.

The five implementations represent different engineering approaches:

| Implementation | Primary responsibility |
|---|---|
| Python | Complete authentication workflow simulation |
| JavaScript | Asynchronous authentication and event-driven auditing |
| C++17 | Authentication domain engine and state management |
| Java 17 | Enterprise identity and session services |
| PostgreSQL | Persistent identity, session, and audit data |

The system separates identity verification from session management. A successfully verified password establishes an authenticated login, while a valid session allows subsequent requests to reuse that authentication state without repeatedly submitting the password.

## 2. Authentication Architecture

The principal workflow is:

Registration
→ Input validation
→ Password hashing
→ Account persistence
→ Login request
→ Password verification
→ Session creation
→ Cookie issuance
→ Session validation
→ Logout or expiration

Authentication has two distinct stages:

- **Credential verification:** Establishes whether the submitted identity credentials are valid.
- **Session validation:** Determines whether an existing authenticated session remains valid and authorized.

A successful login does not mean that every subsequent request is automatically authenticated. The application must validate the associated session.

## 3. Account Registration

Registration creates a new identity record.

The application performs these operations:

1. Normalize the email address.
2. Validate the email format.
3. Validate password length and input constraints.
4. Generate a cryptographically random salt.
5. Derive a password hash using an appropriate password-hashing algorithm.
6. Store the account identifier, email, password hash, and account status.
7. Reject duplicate email addresses.

Email normalization prevents inconsistent representations of the same account identifier.

A database uniqueness constraint provides an additional safeguard against duplicate registrations. Application-level checks alone are insufficient because simultaneous registration requests can pass the same preliminary check.

The database uses a unique constraint on the normalized email address.

Account states include:

| State | Meaning |
|---|---|
| ACTIVE | Account can authenticate |
| LOCKED | Account is temporarily restricted |
| DISABLED | Account access is administratively prohibited |
| PENDING_VERIFICATION | Email verification is incomplete |

An account's registration state is distinct from its session state.

## 4. Password Hashing

Passwords must never be stored as plaintext.

A password hash is produced using a password-based key derivation function. The implementation uses computationally expensive operations to increase the cost of password guessing.

### Python implementation

The Python program uses:

- PBKDF2-HMAC-SHA256
- Random 16-byte salts
- 600,000 iterations
- 32-byte derived keys
- Constant-time comparison using `hmac.compare_digest`

The encoded password record contains the algorithm, iteration count, salt, and derived key.

### JavaScript implementation

The Node.js implementation uses asynchronous `crypto.scrypt`.

Scrypt is memory-hard, meaning that password guessing requires substantial memory resources as well as computational effort.

Its asynchronous interface avoids unnecessarily blocking the main JavaScript execution thread while password derivation is performed.

### C++17 implementation

Standard C++17 does not provide a built-in cryptographic password-hashing implementation.

The program therefore defines a `PasswordHasher` interface and uses a demonstration-only implementation for executable domain testing.

The demonstration hash is deliberately not presented as secure. A production implementation must connect this interface to a vetted Argon2id, scrypt, or PBKDF2 implementation.

### Java implementation

Java uses `PBKDF2WithHmacSHA256` through `SecretKeyFactory` and `PBEKeySpec`.

The derived key is compared with the stored key using `MessageDigest.isEqual`.

The password character array and password specification are cleared after derivation.

### PostgreSQL implementation

The database stores encoded password hashes supplied by the application.

It does not receive plaintext passwords or perform password verification.

This division reduces the risk of exposing credentials through SQL statements, database logs, or database-side procedures.

### Salt and hash distinction

A salt is a random value associated with a password hash.

Two accounts with the same password should normally have different stored hashes because their salts differ.

A salt is not a secret key. Its purpose is to prevent identical passwords from producing identical stored password records and to make precomputed password attacks less effective.

Password hashing is also different from ordinary fast hashing. A general-purpose SHA-256 digest alone is not an appropriate password-storage mechanism.

## 5. Login and Credential Verification

Login compares submitted credentials with the account's stored password record.

The process is:

- Normalize the submitted email.
- Locate the account.
- Check its current state.
- Check any active account lock.
- Verify the submitted password against the stored hash.
- Reset the failure counter after successful authentication.
- Create a new session.
- Record the authentication event.

Incorrect credentials are rejected without revealing whether the email address exists.

The Python and JavaScript implementations perform dummy password verification for nonexistent accounts to reduce timing differences between unknown-account and incorrect-password responses.

This technique does not eliminate every possible timing or account-enumeration risk.

### Failed login handling

The implementations use a configurable failed-attempt threshold.

The default policy is:

| Parameter | Value |
|---|---:|
| Maximum consecutive failures | 5 |
| Lock duration | 300 seconds |
| Session lifetime | 1,800 seconds |

The account becomes temporarily locked after the configured number of failed attempts.

A successful login resets the failure counter.

The JavaScript implementation emits audit events when an account becomes locked. The Java implementation records the corresponding events in an audit collection.

The SQL implementation maintains the failure counter and lock timestamp through a database function.

A production deployment should combine account-level controls with IP-based throttling, distributed rate limiting, monitoring, and protections against automated credential attacks. Account lockout alone can be abused to deny service to legitimate users.

## 6. Session Management

A session represents an authenticated interaction between a user and an application.

A session record contains:

- Session identifier
- Account identifier
- Token hash
- Creation timestamp
- Expiration timestamp
- Last-access timestamp
- Session status

The application generates a cryptographically random session token after successful credential verification.

The browser receives the original token, while the persistent session repository stores its hash.

The database therefore does not need to store the bearer token itself.

### Session lifecycle

A session follows these states:

| State | Description |
|---|---|
| ACTIVE | Session is valid and has not expired |
| EXPIRED | Session lifetime has ended |
| REVOKED | Session has been explicitly invalidated |

The session-validation process checks:

1. Whether the token exists.
2. Whether its hash identifies a stored session.
3. Whether the session has been revoked.
4. Whether its expiration timestamp has passed.
5. Whether the associated account remains active.

The session is rejected when any required condition fails.

### Session expiration

Expiration is calculated when the session is created.

The default lifetime is 30 minutes.

A production system may also implement an absolute session lifetime and an independent idle timeout.

An idle timeout restricts sessions that have not been used for a configured period. An absolute lifetime limits the total duration of a session regardless of activity.

These are separate security controls.

### Session invalidation

Sessions must be invalidated when security-sensitive account changes occur.

The implementations support:

- Explicit logout
- Password changes
- Account disabling
- Expiration
- Revocation of all sessions belonging to an account

Password changes invalidate existing sessions to prevent previously issued credentials from continuing to provide access.

## 7. Browser Cookies

Cookies provide a mechanism for transferring session identifiers between a browser and a web application.

The project creates cookies with the following attributes:

| Attribute | Purpose |
|---|---|
| HttpOnly | Prevents ordinary JavaScript access to the cookie |
| Secure | Restricts transmission to secure HTTPS connections |
| SameSite=Strict | Restricts cross-site cookie transmission |
| Path=/ | Makes the cookie available throughout the application |
| Max-Age | Specifies the cookie's lifetime |

### HttpOnly

An HttpOnly cookie cannot be accessed through ordinary browser JavaScript APIs.

This reduces the risk of session-token theft through some cross-site scripting attacks.

It does not eliminate the underlying cross-site scripting vulnerability.

### Secure

The Secure attribute restricts cookie transmission to HTTPS connections.

Production authentication systems should use HTTPS throughout the application, not only on the login page.

### SameSite

SameSite controls how cookies are sent with cross-site requests.

The project uses Strict as its default policy.

Lax and None are alternative values with different cross-site behavior.

SameSite=None requires Secure.

SameSite is one component of cross-site request forgery protection. Applications may still require anti-CSRF tokens and appropriate request-origin validation.

### Cookie expiration

The browser cookie lifetime and server-side session lifetime should be coordinated.

Deleting a browser cookie does not automatically invalidate the server-side session.

Similarly, server-side session revocation does not guarantee that an existing browser cookie has disappeared.

Both sides must be handled correctly.

## 8. Pulling the Authentication Components Together

The following relationship separates the responsibilities of the system:

```text
                 USER
                   |
                   v
          REGISTRATION SERVICE
                   |
                   v
           INPUT VALIDATION
                   |
                   v
            PASSWORD HASHING
                   |
                   v
            ACCOUNT DATABASE
                   |
                   |
              LOGIN REQUEST
                   |
                   v
          CREDENTIAL VERIFICATION
                   |
             +-----+-----+
             |           |
          INVALID       VALID
             |           |
             v           v
       FAILURE LOG    SESSION CREATION
             |           |
        ACCOUNT         TOKEN
        LOCKOUT          |
                        v
                  TOKEN HASHING
                        |
                        v
                 SESSION DATABASE
                        |
                        v
                   HTTP COOKIE
                        |
                        v
                 AUTHENTICATED
                   REQUESTS
                        |
                        v
                 SESSION CHECK
                        |
                  +-----+-----+
                  |           |
                VALID       INVALID
                  |           |
                  v           v
               ACCESS       REJECT
