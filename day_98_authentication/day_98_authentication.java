import java.security.GeneralSecurityException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.Collectors;

import javax.crypto.SecretKeyFactory;
import javax.crypto.spec.PBEKeySpec;

/*
 * Enterprise Authentication and Identity Management
 *
 * Java 17 standard library only.
 *
 * Includes:
 * - Account registration
 * - PBKDF2-HMAC-SHA256 password hashing
 * - Login and lockout policies
 * - Session creation and validation
 * - Cookie security configuration
 * - Password changes
 * - Account disabling
 * - Session revocation
 * - Immutable response records
 */

// ============================================================
// Domain exceptions
// ============================================================

class AuthenticationException extends RuntimeException {
    public AuthenticationException(String message) {
        super(message);
    }
}

class ValidationException extends AuthenticationException {
    public ValidationException(String message) {
        super(message);
    }
}

class DuplicateAccountException extends AuthenticationException {
    public DuplicateAccountException(String message) {
        super(message);
    }
}

// ============================================================
// Enumerations
// ============================================================

enum AccountStatus {
    ACTIVE,
    LOCKED,
    DISABLED
}

enum SessionStatus {
    ACTIVE,
    REVOKED,
    EXPIRED
}

enum AuthenticationEvent {
    REGISTERED,
    LOGIN_SUCCESS,
    LOGIN_FAILURE,
    ACCOUNT_LOCKED,
    LOGOUT,
    PASSWORD_CHANGED,
    ACCOUNT_DISABLED
}

// ============================================================
// Immutable configuration
// ============================================================

record SecurityPolicy(
    int passwordIterations,
    int saltLength,
    int keyLength,
    int sessionLifetimeSeconds,
    int maximumFailedAttempts,
    int lockDurationSeconds
) {
    SecurityPolicy {
        if (
            passwordIterations < 100_000 ||
            saltLength < 16 ||
            keyLength < 32 ||
            sessionLifetimeSeconds <= 0 ||
            maximumFailedAttempts <= 0 ||
            lockDurationSeconds <= 0
        ) {
            throw new IllegalArgumentException(
                "Invalid security policy."
            );
        }
    }

    static SecurityPolicy standard() {
        return new SecurityPolicy(
            600_000,
            16,
            256,
            1800,
            5,
            300
        );
    }
}

// ============================================================
// Password service
// ============================================================

final class PasswordService {

    private final SecurityPolicy policy;
    private final SecureRandom random = new SecureRandom();

    PasswordService(SecurityPolicy policy) {
        this.policy = Objects.requireNonNull(policy);
    }

    String hash(String password) {
        validatePassword(password);

        byte[] salt = new byte[policy.saltLength()];
        random.nextBytes(salt);

        byte[] derived = derive(
            password.toCharArray(),
            salt,
            policy.passwordIterations(),
            policy.keyLength()
        );

        return String.join(
            "$",
            "pbkdf2_sha256",
            Integer.toString(policy.passwordIterations()),
            Base64.getEncoder().encodeToString(salt),
            Base64.getEncoder().encodeToString(derived)
        );
    }

    boolean verify(String password, String encoded) {
        if (password == null || encoded == null) {
            return false;
        }

        try {
            String[] parts = encoded.split("\\$", -1);

            if (parts.length != 4) {
                return false;
            }

            if (!parts[0].equals("pbkdf2_sha256")) {
                return false;
            }

            int iterations = Integer.parseInt(parts[1]);

            if (
                iterations < 100_000 ||
                iterations > 2_000_000
            ) {
                return false;
            }

            byte[] salt = Base64.getDecoder().decode(parts[2]);
            byte[] expected = Base64.getDecoder().decode(parts[3]);

            if (
                salt.length != policy.saltLength() ||
                expected.length != policy.keyLength() / 8
            ) {
                return false;
            }

            byte[] actual = derive(
                password.toCharArray(),
                salt,
                iterations,
                policy.keyLength()
            );

            return java.security.MessageDigest.isEqual(
                actual,
                expected
            );

        } catch (
            IllegalArgumentException |
            GeneralSecurityException exception
        ) {
            return false;
        }
    }

    private byte[] derive(
        char[] password,
        byte[] salt,
        int iterations,
        int keyLength
    ) {
        PBEKeySpec specification = new PBEKeySpec(
            password,
            salt,
            iterations,
            keyLength
        );

        try {
            SecretKeyFactory factory =
                SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256");

            return factory.generateSecret(specification).getEncoded();

        } catch (GeneralSecurityException exception) {
            throw new IllegalStateException(
                "Password hashing unavailable.",
                exception
            );

        } finally {
            specification.clearPassword();

            java.util.Arrays.fill(password, '\0');
        }
    }

    private static void validatePassword(String password) {
        if (password == null || password.length() < 12) {
            throw new ValidationException(
                "Password must contain at least 12 characters."
            );
        }

        if (password.length() > 1024) {
            throw new ValidationException("Password too long.");
        }
    }
}

// ============================================================
// Domain records
// ============================================================

record RegistrationRequest(String email, String password) {}

record LoginRequest(String email, String password) {}

record UserIdentity(String id, String email) {}

record LoginResponse(
    UserIdentity identity,
    String sessionToken,
    long expiresAt
) {}

record AuditRecord(
    AuthenticationEvent event,
    String userId,
    long timestamp
) {}

// ============================================================
// Mutable account aggregate
// ============================================================

final class Account {

    private final String id;
    private final String email;
    private String passwordHash;

    private AccountStatus status = AccountStatus.ACTIVE;
    private int failedAttempts;
    private long lockedUntil;
    private final long createdAt;

    Account(String email, String passwordHash) {
        this.id = UUID.randomUUID().toString();
        this.email = email;
        this.passwordHash = passwordHash;
        this.createdAt = System.currentTimeMillis();
    }

    String id() {
        return id;
    }

    String email() {
        return email;
    }

    String passwordHash() {
        return passwordHash;
    }

    void updatePassword(String hash) {
        passwordHash = hash;
    }

    AccountStatus status() {
        return status;
    }

    void setStatus(AccountStatus status) {
        this.status = status;
    }

    int failedAttempts() {
        return failedAttempts;
    }

    void incrementFailures() {
        failedAttempts++;
    }

    void resetFailures() {
        failedAttempts = 0;
    }

    long lockedUntil() {
        return lockedUntil;
    }

    void setLockedUntil(long value) {
        lockedUntil = value;
    }

    long createdAt() {
        return createdAt;
    }
}

// ============================================================
// Session aggregate
// ============================================================

final class UserSession {

    private final String id;
    private final String tokenHash;
    private final String userId;
    private final long createdAt;
    private final long expiresAt;

    private long lastAccessed;
    private SessionStatus status = SessionStatus.ACTIVE;

    UserSession(
        String tokenHash,
        String userId,
        int lifetimeSeconds
    ) {
        this.id = UUID.randomUUID().toString();
        this.tokenHash = tokenHash;
        this.userId = userId;

        this.createdAt = System.currentTimeMillis();
        this.lastAccessed = createdAt;

        this.expiresAt =
            createdAt + lifetimeSeconds * 1000L;
    }

    String id() {
        return id;
    }

    String userId() {
        return userId;
    }

    long expiresAt() {
        return expiresAt;
    }

    SessionStatus status() {
        return status;
    }

    void revoke() {
        status = SessionStatus.REVOKED;
    }

    boolean isValid(long now) {
        if (status != SessionStatus.ACTIVE) {
            return false;
        }

        if (now >= expiresAt) {
            status = SessionStatus.EXPIRED;
            return false;
        }

        lastAccessed = now;

        return true;
    }
}

// ============================================================
// Account repository
// ============================================================

final class AccountRepository {

    private final Map<String, Account> accounts =
        new ConcurrentHashMap<>();

    private final Map<String, String> emailIndex =
        new ConcurrentHashMap<>();

    synchronized Account create(
        String email,
        String passwordHash
    ) {
        if (emailIndex.containsKey(email)) {
            throw new DuplicateAccountException(
                "Account already exists."
            );
        }

        Account account = new Account(email, passwordHash);

        accounts.put(account.id(), account);
        emailIndex.put(email, account.id());

        return account;
    }

    Account findByEmail(String email) {
        String id = emailIndex.get(email);

        return id == null ? null : accounts.get(id);
    }

    Account findById(String id) {
        return accounts.get(id);
    }
}

// ============================================================
// Session repository
// ============================================================

final class SessionRepository {

    private final Map<String, UserSession> sessions =
        new ConcurrentHashMap<>();

    private static String hashToken(String token) {
        try {
            java.security.MessageDigest digest =
                java.security.MessageDigest.getInstance("SHA-256");

            byte[] result = digest.digest(
                token.getBytes(java.nio.charset.StandardCharsets.UTF_8)
            );

            return Base64.getEncoder().encodeToString(result);

        } catch (GeneralSecurityException exception) {
            throw new IllegalStateException(exception);
        }
    }

    UserSession create(
        String token,
        String userId,
        int lifetimeSeconds
    ) {
        String hash = hashToken(token);

        UserSession session = new UserSession(
            hash,
            userId,
            lifetimeSeconds
        );

        sessions.put(hash, session);

        return session;
    }

    UserSession find(String token) {
        if (token == null || token.length() > 256) {
            return null;
        }

        return sessions.get(hashToken(token));
    }

    UserSession validate(String token) {
        UserSession session = find(token);

        if (
            session == null ||
            !session.isValid(System.currentTimeMillis())
        ) {
            return null;
        }

        return session;
    }

    boolean revoke(String token) {
        UserSession session = find(token);

        if (
            session == null ||
            session.status() != SessionStatus.ACTIVE
        ) {
            return false;
        }

        session.revoke();

        return true;
    }

    int revokeAll(String userId) {
        AtomicInteger count = new AtomicInteger();

        sessions.values().stream()
            .filter(session ->
                session.userId().equals(userId) &&
                session.status() == SessionStatus.ACTIVE
            )
            .forEach(session -> {
                session.revoke();
                count.incrementAndGet();
            });

        return count.get();
    }

    int cleanup() {
        int before = sessions.size();

        sessions.entrySet().removeIf(entry -> {
            UserSession session = entry.getValue();

            return !session.isValid(System.currentTimeMillis());
        });

        return before - sessions.size();
    }
}

// ============================================================
// Cookie policy
// ============================================================

record CookiePolicy(
    boolean httpOnly,
    boolean secure,
    String sameSite,
    String path,
    int maxAge
) {
    CookiePolicy {
        if (
            !sameSite.equals("Strict") &&
            !sameSite.equals("Lax") &&
            !sameSite.equals("None")
        ) {
            throw new IllegalArgumentException("Invalid SameSite value.");
        }

        if (sameSite.equals("None") && !secure) {
            throw new IllegalArgumentException(
                "SameSite=None requires Secure."
            );
        }

        if (maxAge < 0 || path == null || !path.startsWith("/")) {
            throw new IllegalArgumentException("Invalid cookie policy.");
        }
    }

    String create(String token) {
        StringBuilder result = new StringBuilder();

        result.append("session_id=").append(token);
        result.append("; Path=").append(path);
        result.append("; Max-Age=").append(maxAge);

        if (httpOnly) result.append("; HttpOnly");
        if (secure) result.append("; Secure");

        result.append("; SameSite=").append(sameSite);

        return result.toString();
    }

    String clear() {
        return "session_id=; Path=" + path
            + "; Max-Age=0; HttpOnly; Secure; SameSite=" + sameSite;
    }
}

// ============================================================
// Authentication application service
// ============================================================

final class AuthenticationService {

    private final AccountRepository accounts;
    private final SessionRepository sessions;
    private final PasswordService passwords;
    private final SecurityPolicy policy;

    private final java.util.List<AuditRecord> auditLog =
        new java.util.concurrent.CopyOnWriteArrayList<>();

    AuthenticationService(SecurityPolicy policy) {
        this.policy = policy;
        this.accounts = new AccountRepository();
        this.sessions = new SessionRepository();
        this.passwords = new PasswordService(policy);
    }

    private void audit(
        AuthenticationEvent event,
        String userId
    ) {
        auditLog.add(
            new AuditRecord(
                event,
                userId,
                System.currentTimeMillis()
            )
        );
    }

    static String normalizeEmail(String email) {
        if (email == null) {
            throw new ValidationException("Email is required.");
        }

        String normalized = email.trim().toLowerCase();

        if (
            normalized.length() > 254 ||
            !normalized.matches("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
        ) {
            throw new ValidationException("Invalid email.");
        }

        return normalized;
    }

    UserIdentity register(RegistrationRequest request) {
        String email = normalizeEmail(request.email());

        String passwordHash = passwords.hash(request.password());

        Account account = accounts.create(email, passwordHash);

        audit(AuthenticationEvent.REGISTERED, account.id());

        return new UserIdentity(account.id(), account.email());
    }

    LoginResponse login(LoginRequest request) {
        String email = normalizeEmail(request.email());

        Account account = accounts.findByEmail(email);

        if (account == null) {
            throw new AuthenticationException(
                "Invalid credentials."
            );
        }

        if (account.status() == AccountStatus.DISABLED) {
            throw new AuthenticationException("Account disabled.");
        }

        long now = System.currentTimeMillis();

        if (now < account.lockedUntil()) {
            throw new AuthenticationException(
                "Account temporarily locked."
            );
        }

        if (!passwords.verify(
            request.password(),
            account.passwordHash()
        )) {
            account.incrementFailures();

            audit(AuthenticationEvent.LOGIN_FAILURE, account.id());

            if (
                account.failedAttempts() >=
                policy.maximumFailedAttempts()
            ) {
                account.setStatus(AccountStatus.LOCKED);

                account.setLockedUntil(
                    now + policy.lockDurationSeconds() * 1000L
                );

                account.resetFailures();

                audit(
                    AuthenticationEvent.ACCOUNT_LOCKED,
                    account.id()
                );
            }

            throw new AuthenticationException(
                "Invalid credentials."
            );
        }

        account.resetFailures();
        account.setLockedUntil(0);

        if (account.status() == AccountStatus.LOCKED) {
            account.setStatus(AccountStatus.ACTIVE);
        }

        byte[] random = new byte[32];

        new SecureRandom().nextBytes(random);

        String token = Base64.getUrlEncoder()
            .withoutPadding()
            .encodeToString(random);

        UserSession session = sessions.create(
            token,
            account.id(),
            policy.sessionLifetimeSeconds()
        );

        audit(AuthenticationEvent.LOGIN_SUCCESS, account.id());

        return new LoginResponse(
            new UserIdentity(account.id(), account.email()),
            token,
            session.expiresAt()
        );
    }

    UserIdentity authenticate(String token) {
        UserSession session = sessions.validate(token);

        if (session == null) {
            throw new AuthenticationException(
                "Invalid or expired session."
            );
        }

        Account account = accounts.findById(session.userId());

        if (
            account == null ||
            account.status() != AccountStatus.ACTIVE
        ) {
            sessions.revoke(token);

            throw new AuthenticationException(
                "Account unavailable."
            );
        }

        return new UserIdentity(
            account.id(),
            account.email()
        );
    }

    boolean logout(String token) {
        UserSession session = sessions.find(token);

        boolean result = sessions.revoke(token);

        if (result && session != null) {
            audit(AuthenticationEvent.LOGOUT, session.userId());
        }

        return result;
    }

    void changePassword(
        String token,
        String currentPassword,
        String newPassword
    ) {
        UserIdentity identity = authenticate(token);

        Account account = accounts.findById(identity.id());

        if (!passwords.verify(
            currentPassword,
            account.passwordHash()
        )) {
            throw new AuthenticationException(
                "Invalid current password."
            );
        }

        account.updatePassword(passwords.hash(newPassword));

        sessions.revokeAll(account.id());

        audit(AuthenticationEvent.PASSWORD_CHANGED, account.id());
    }

    void disableAccount(String userId) {
        Account account = accounts.findById(userId);

        if (account == null) {
            throw new AuthenticationException("Account not found.");
        }

        account.setStatus(AccountStatus.DISABLED);

        sessions.revokeAll(userId);

        audit(AuthenticationEvent.ACCOUNT_DISABLED, userId);
    }

    int cleanupSessions() {
        return sessions.cleanup();
    }

    java.util.List<AuditRecord> auditRecords() {
        return Collections.unmodifiableList(auditLog);
    }
}

// ============================================================
// Enterprise application entry point
// ============================================================

public class AuthenticationSystem {

    public static void main(String[] args) {

        SecurityPolicy policy = SecurityPolicy.standard();

        AuthenticationService service =
            new AuthenticationService(policy);

        System.out.println("ENTERPRISE AUTHENTICATION SYSTEM");
        System.out.println("=================================");

        UserIdentity user = service.register(
            new RegistrationRequest(
                "developer@example.com",
                "StrongPassword123!"
            )
        );

        System.out.println("\nRegistration successful: " + user.email());

        LoginResponse response = service.login(
            new LoginRequest(
                "developer@example.com",
                "StrongPassword123!"
            )
        );

        System.out.println("Login successful.");

        CookiePolicy cookiePolicy = new CookiePolicy(
            true,
            true,
            "Strict",
            "/",
            policy.sessionLifetimeSeconds()
        );

        System.out.println(
            "Cookie: " + cookiePolicy.create(response.sessionToken())
        );

        UserIdentity authenticated = service.authenticate(
            response.sessionToken()
        );

        System.out.println(
            "Authenticated identity: " + authenticated.email()
        );

        service.logout(response.sessionToken());

        try {
            service.authenticate(response.sessionToken());
        } catch (AuthenticationException exception) {
            System.out.println(
                "Revoked session rejected successfully."
            );
        }

        LoginResponse secondLogin = service.login(
            new LoginRequest(
                "developer@example.com",
                "StrongPassword123!"
            )
        );

        service.changePassword(
            secondLogin.sessionToken(),
            "StrongPassword123!",
            "NewEnterprisePassword456!"
        );

        System.out.println("Password changed successfully.");

        try {
            service.authenticate(secondLogin.sessionToken());
        } catch (AuthenticationException exception) {
            System.out.println(
                "Previous sessions invalidated successfully."
            );
        }

        System.out.println("\nAudit records:");

        service.auditRecords().forEach(record ->
            System.out.println(
                record.event() + " | "
                + record.userId() + " | "
                + record.timestamp()
            )
        );

        System.out.println("\nSession cleanup completed: "
            + service.cleanupSessions());
    }
}
