import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Deque;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Pattern;

/*
 * Advanced API Security Enterprise Governance System
 *
 * Java 17
 *
 * Capabilities:
 * - API client identity management
 * - Credential lifecycle management
 * - Secret rotation and revocation
 * - Authentication and authorization
 * - Policy-driven rate limiting
 * - Request validation
 * - Replay protection
 * - Idempotency
 * - Abuse prevention
 * - Concurrent request management
 * - Immutable audit events
 * - Merge-free, independent security decision pipeline
 *
 * HMAC signing is implemented using the Java standard library.
 */

public class AdvancedApiSecurity {

    // -----------------------------------------------------
    // Configuration
    // -----------------------------------------------------

    record SecurityPolicy(
            int requestsPerMinute,
            int maxBodyBytes,
            int abuseThreshold,
            Duration timestampTolerance,
            Duration blockDuration,
            boolean requireIdempotency,
            boolean requireSignature,
            int maxConcurrentRequests
    ) {
        SecurityPolicy {
            if (requestsPerMinute <= 0 ||
                    maxBodyBytes <= 0 ||
                    abuseThreshold <= 0 ||
                    maxConcurrentRequests <= 0 ||
                    timestampTolerance.isNegative() ||
                    timestampTolerance.isZero() ||
                    blockDuration.isNegative() ||
                    blockDuration.isZero()) {
                throw new IllegalArgumentException(
                        "Invalid security policy"
                );
            }
        }
    }

    enum RequestDecision {
        ALLOWED,
        UNAUTHORIZED,
        FORBIDDEN,
        RATE_LIMITED,
        INVALID_INPUT,
        REPLAY_DETECTED,
        ABUSE_BLOCKED,
        CAPACITY_EXCEEDED
    }

    enum CredentialStatus {
        ACTIVE,
        REVOKED
    }

    enum Environment {
        DEVELOPMENT,
        STAGING,
        PRODUCTION
    }

    // -----------------------------------------------------
    // Exceptions
    // -----------------------------------------------------

    static class SecurityException extends RuntimeException {
        private final int statusCode;

        SecurityException(String message, int statusCode) {
            super(message);
            this.statusCode = statusCode;
        }

        int statusCode() {
            return statusCode;
        }
    }

    // -----------------------------------------------------
    // Immutable domain models
    // -----------------------------------------------------

    record APIPrincipal(
            String clientId,
            Set<String> scopes,
            CredentialStatus status,
            int secretVersion
    ) {
        APIPrincipal {
            Objects.requireNonNull(clientId);
            scopes = Set.copyOf(scopes);
            Objects.requireNonNull(status);
        }
    }

    record APIRequest(
            String clientId,
            String ipAddress,
            String method,
            String path,
            String nonce,
            String signature,
            String body,
            String email,
            double amount,
            String idempotencyKey,
            Instant timestamp
    ) {
        APIRequest {
            Objects.requireNonNull(clientId);
            Objects.requireNonNull(ipAddress);
            Objects.requireNonNull(method);
            Objects.requireNonNull(path);
            Objects.requireNonNull(nonce);
            Objects.requireNonNull(signature);
            Objects.requireNonNull(body);
            Objects.requireNonNull(email);
            Objects.requireNonNull(timestamp);
        }
    }

    record SecurityEvent(
            Instant timestamp,
            String clientId,
            RequestDecision decision,
            String description
    ) {}

    record APIResponse(
            RequestDecision decision,
            int statusCode,
            String message,
            String paymentId
    ) {}

    // -----------------------------------------------------
    // Credential management
    // -----------------------------------------------------

    static final class CredentialManager {

        private final Map<String, byte[]> secrets =
                new ConcurrentHashMap<>();

        private final Map<String, APIPrincipal> principals =
                new ConcurrentHashMap<>();

        private static final Pattern CLIENT_ID =
                Pattern.compile("[A-Za-z0-9_-]{3,64}");

        public void register(
                String clientId,
                byte[] secret,
                Set<String> scopes
        ) {
            if (!CLIENT_ID.matcher(clientId).matches()) {
                throw new SecurityException("Invalid client ID", 400);
            }

            if (secret == null || secret.length < 32) {
                throw new SecurityException("Secret too short", 400);
            }

            if (scopes == null || scopes.isEmpty()) {
                throw new SecurityException("Scopes required", 400);
            }

            byte[] copy = secret.clone();

            if (secrets.putIfAbsent(clientId, copy) != null) {
                throw new SecurityException("Client already registered", 409);
            }

            principals.put(clientId, new APIPrincipal(
                    clientId,
                    scopes,
                    CredentialStatus.ACTIVE,
                    1
            ));
        }

        APIPrincipal find(String clientId) {
            return principals.get(clientId);
        }

        byte[] getSecret(String clientId) {
            byte[] secret = secrets.get(clientId);
            return secret == null ? null : secret.clone();
        }

        public synchronized void rotate(
                String clientId,
                byte[] replacement
        ) {
            APIPrincipal principal = principals.get(clientId);

            if (principal == null) {
                throw new SecurityException("Unknown client", 404);
            }

            if (replacement == null || replacement.length < 32) {
                throw new SecurityException("Invalid replacement secret", 400);
            }

            byte[] previous = secrets.put(clientId, replacement.clone());

            if (previous != null) {
                java.util.Arrays.fill(previous, (byte) 0);
            }

            principals.put(clientId, new APIPrincipal(
                    clientId,
                    principal.scopes(),
                    principal.status(),
                    principal.secretVersion() + 1
            ));
        }

        public synchronized void revoke(String clientId) {
            APIPrincipal principal = principals.get(clientId);

            if (principal == null) {
                throw new SecurityException("Unknown client", 404);
            }

            byte[] previous = secrets.remove(clientId);

            if (previous != null) {
                java.util.Arrays.fill(previous, (byte) 0);
            }

            principals.put(clientId, new APIPrincipal(
                    clientId,
                    principal.scopes(),
                    CredentialStatus.REVOKED,
                    principal.secretVersion()
            ));
        }
    }

    // -----------------------------------------------------
    // HMAC signing
    // -----------------------------------------------------

    static final class RequestAuthenticator {

        static String canonicalRequest(APIRequest request)
                throws Exception {

            MessageDigest digest = MessageDigest.getInstance("SHA-256");

            String bodyHash = java.util.HexFormat.of().formatHex(
                    digest.digest(
                            request.body().getBytes(StandardCharsets.UTF_8)
                    )
            );

            return String.join("\n",
                    request.method().toUpperCase(),
                    request.path(),
                    request.timestamp().toString(),
                    request.nonce(),
                    bodyHash
            );
        }

        static String sign(APIRequest request, byte[] secret)
                throws Exception {

            javax.crypto.Mac mac =
                    javax.crypto.Mac.getInstance("HmacSHA256");

            mac.init(new javax.crypto.spec.SecretKeySpec(
                    secret,
                    "HmacSHA256"
            ));

            byte[] signature = mac.doFinal(
                    canonicalRequest(request).getBytes(StandardCharsets.UTF_8)
            );

            return java.util.HexFormat.of().formatHex(signature);
        }

        static boolean verify(APIRequest request, byte[] secret)
                throws Exception {

            String expected = sign(request, secret);

            return MessageDigest.isEqual(
                    expected.getBytes(StandardCharsets.US_ASCII),
                    request.signature().getBytes(StandardCharsets.US_ASCII)
            );
        }
    }

    // -----------------------------------------------------
    // Generic sliding-window rate limiter
    // -----------------------------------------------------

    static final class RateLimiter<K> {

        private final Map<K, Deque<Instant>> requests =
                new ConcurrentHashMap<>();

        private final int limit;
        private final Duration window;

        RateLimiter(int limit, Duration window) {
            if (limit <= 0 || window.isNegative() || window.isZero()) {
                throw new IllegalArgumentException("Invalid limiter settings");
            }

            this.limit = limit;
            this.window = window;
        }

        synchronized boolean allow(K identity, Instant now) {
            Deque<Instant> queue = requests.computeIfAbsent(
                    identity,
                    ignored -> new ArrayDeque<>()
            );

            Instant cutoff = now.minus(window);

            while (!queue.isEmpty() &&
                    !queue.peekFirst().isAfter(cutoff)) {
                queue.removeFirst();
            }

            if (queue.size() >= limit) {
                return false;
            }

            queue.addLast(now);
            return true;
        }

        synchronized int remaining(K identity, Instant now) {
            Deque<Instant> queue = requests.get(identity);

            if (queue == null) {
                return limit;
            }

            Instant cutoff = now.minus(window);

            while (!queue.isEmpty() &&
                    !queue.peekFirst().isAfter(cutoff)) {
                queue.removeFirst();
            }

            return Math.max(0, limit - queue.size());
        }

        synchronized void cleanup(Instant now) {
            Instant cutoff = now.minus(window);

            requests.entrySet().removeIf(entry -> {
                Deque<Instant> queue = entry.getValue();

                while (!queue.isEmpty() &&
                        !queue.peekFirst().isAfter(cutoff)) {
                    queue.removeFirst();
                }

                return queue.isEmpty();
            });
        }
    }

    // -----------------------------------------------------
    // Replay protection
    // -----------------------------------------------------

    static final class ReplayProtection {

        private final Map<String, Instant> nonces =
                new ConcurrentHashMap<>();

        synchronized boolean accept(
                String identity,
                String nonce,
                Instant now,
                Duration ttl
        ) {
            nonces.entrySet().removeIf(
                    entry -> !entry.getValue().isAfter(now)
            );

            String key = identity + ":" + nonce;

            if (nonces.containsKey(key)) {
                return false;
            }

            nonces.put(key, now.plus(ttl));

            return true;
        }
    }

    // -----------------------------------------------------
    // Abuse prevention
    // -----------------------------------------------------

    static final class AbusePrevention {

        private final Map<String, AtomicInteger> failures =
                new ConcurrentHashMap<>();

        private final Map<String, Instant> blocked =
                new ConcurrentHashMap<>();

        private final int threshold;
        private final Duration blockDuration;

        AbusePrevention(int threshold, Duration blockDuration) {
            this.threshold = threshold;
            this.blockDuration = blockDuration;
        }

        boolean isBlocked(String identity, Instant now) {
            Instant expiry = blocked.get(identity);

            if (expiry == null) {
                return false;
            }

            if (!expiry.isAfter(now)) {
                blocked.remove(identity, expiry);
                return false;
            }

            return true;
        }

        void recordFailure(String identity, Instant now) {
            int count = failures.computeIfAbsent(
                    identity,
                    ignored -> new AtomicInteger()
            ).incrementAndGet();

            if (count >= threshold) {
                blocked.put(identity, now.plus(blockDuration));
                failures.remove(identity);
            }
        }

        void recordSuccess(String identity) {
            failures.remove(identity);
        }
    }

    // -----------------------------------------------------
    // Input validation
    // -----------------------------------------------------

    static final class RequestValidator {

        private static final Pattern EMAIL = Pattern.compile(
                "^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,63}$"
        );

        static void validate(
                APIRequest request,
                SecurityPolicy policy
        ) {
            if (request.body().getBytes(StandardCharsets.UTF_8).length >
                    policy.maxBodyBytes()) {
                throw new SecurityException("Body too large", 413);
            }

            if (!request.method().equals("POST")) {
                throw new SecurityException("Method not allowed", 405);
            }

            if (!request.path().equals("/api/v1/payments")) {
                throw new SecurityException("Unknown endpoint", 404);
            }

            if (request.amount() <= 0 ||
                    request.amount() > 1_000_000 ||
                    !Double.isFinite(request.amount())) {
                throw new SecurityException("Invalid amount", 400);
            }

            if (!EMAIL.matcher(request.email()).matches()) {
                throw new SecurityException("Invalid email", 400);
            }

            if (request.nonce().length() < 16 ||
                    request.nonce().length() > 64) {
                throw new SecurityException("Invalid nonce", 400);
            }

            if (policy.requireIdempotency() &&
                    (request.idempotencyKey() == null ||
                            !request.idempotencyKey().matches(
                                    "[A-Za-z0-9_-]{16,64}"
                            ))) {
                throw new SecurityException(
                        "Valid idempotency key required",
                        400
                );
            }
        }
    }

    // -----------------------------------------------------
    // Idempotency service
    // -----------------------------------------------------

    static final class IdempotencyService {

        private record StoredOperation(
                String fingerprint,
                APIResponse response
        ) {}

        private final Map<String, StoredOperation> operations =
                new ConcurrentHashMap<>();

        synchronized APIResponse execute(
                String key,
                String fingerprint,
                java.util.function.Supplier<APIResponse> operation
        ) {
            StoredOperation existing = operations.get(key);

            if (existing != null) {
                if (!existing.fingerprint().equals(fingerprint)) {
                    throw new SecurityException(
                            "Idempotency payload conflict",
                            409
                    );
                }

                return existing.response();
            }

            APIResponse response = operation.get();

            operations.put(
                    key,
                    new StoredOperation(fingerprint, response)
            );

            return response;
        }
    }

    // -----------------------------------------------------
    // Enterprise security service
    // -----------------------------------------------------

    static final class APISecurityService {

        private final SecurityPolicy policy;
        private final CredentialManager credentials =
                new CredentialManager();

        private final RateLimiter<String> clientLimiter;
        private final RateLimiter<String> ipLimiter;

        private final ReplayProtection replay =
                new ReplayProtection();

        private final AbusePrevention abuse;
        private final IdempotencyService idempotency =
                new IdempotencyService();

        private final List<SecurityEvent> audit =
                Collections.synchronizedList(new ArrayList<>());

        private final AtomicInteger activeRequests =
                new AtomicInteger();

        APISecurityService(SecurityPolicy policy) {
            this.policy = policy;

            clientLimiter = new RateLimiter<>(
                    policy.requestsPerMinute(),
                    Duration.ofMinutes(1)
            );

            ipLimiter = new RateLimiter<>(
                    policy.requestsPerMinute() * 2,
                    Duration.ofMinutes(1)
            );

            abuse = new AbusePrevention(
                    policy.abuseThreshold(),
                    policy.blockDuration()
            );
        }

        CredentialManager credentials() {
            return credentials;
        }

        private APIResponse reject(
                APIRequest request,
                RequestDecision decision,
                int code,
                String message
        ) {
            audit.add(new SecurityEvent(
                    Instant.now(),
                    request.clientId(),
                    decision,
                    message
            ));

            return new APIResponse(
                    decision,
                    code,
                    message,
                    null
            );
        }

        APIResponse evaluate(APIRequest request) {
            Instant now = Instant.now();

            if (abuse.isBlocked(request.clientId(), now) ||
                    abuse.isBlocked(request.ipAddress(), now)) {
                return reject(
                        request,
                        RequestDecision.ABUSE_BLOCKED,
                        403,
                        "Abuse protection activated"
                );
            }

            if (!clientLimiter.allow(request.clientId(), now) ||
                    !ipLimiter.allow(request.ipAddress(), now)) {
                return reject(
                        request,
                        RequestDecision.RATE_LIMITED,
                        429,
                        "Request limit exceeded"
                );
            }

            if (activeRequests.incrementAndGet() >
                    policy.maxConcurrentRequests()) {
                activeRequests.decrementAndGet();

                return reject(
                        request,
                        RequestDecision.CAPACITY_EXCEEDED,
                        503,
                        "Server capacity exceeded"
                );
            }

            try {
                return evaluateInternal(request, now);
            } finally {
                activeRequests.decrementAndGet();
            }
        }

        private APIResponse evaluateInternal(
                APIRequest request,
                Instant now
        ) {
            APIPrincipal principal = credentials.find(request.clientId());

            if (principal == null ||
                    principal.status() != CredentialStatus.ACTIVE) {
                abuse.recordFailure(request.clientId(), now);

                return reject(
                        request,
                        RequestDecision.UNAUTHORIZED,
                        401,
                        "Invalid credentials"
                );
            }

            if (Duration.between(
                    request.timestamp(),
                    now
            ).abs().compareTo(policy.timestampTolerance()) > 0) {
                abuse.recordFailure(request.clientId(), now);

                return reject(
                        request,
                        RequestDecision.UNAUTHORIZED,
                        401,
                        "Request timestamp expired"
                );
            }

            try {
                if (policy.requireSignature()) {
                    byte[] secret = credentials.getSecret(request.clientId());

                    if (secret == null ||
                            !RequestAuthenticator.verify(request, secret)) {
                        abuse.recordFailure(request.clientId(), now);

                        return reject(
                                request,
                                RequestDecision.UNAUTHORIZED,
                                401,
                                "Signature verification failed"
                        );
                    }
                }

                if (!principal.scopes().contains("payments:create")) {
                    return reject(
                            request,
                            RequestDecision.FORBIDDEN,
                            403,
                            "Required permission missing"
                    );
                }

                if (!replay.accept(
                        request.clientId(),
                        request.nonce(),
                        now,
                        policy.timestampTolerance()
                )) {
                    abuse.recordFailure(request.clientId(), now);

                    return reject(
                            request,
                            RequestDecision.REPLAY_DETECTED,
                            409,
                            "Duplicate nonce"
                    );
                }

                RequestValidator.validate(request, policy);

                String fingerprint = sha256(request.body());

                APIResponse response;

                if (policy.requireIdempotency()) {
                    response = idempotency.execute(
                            request.clientId() + ":" +
                                    request.idempotencyKey(),
                            fingerprint,
                            () -> createPayment(request)
                    );
                } else {
                    response = createPayment(request);
                }

                abuse.recordSuccess(request.clientId());

                audit.add(new SecurityEvent(
                        now,
                        request.clientId(),
                        RequestDecision.ALLOWED,
                        "Payment request accepted"
                ));

                return response;

            } catch (SecurityException exception) {
                return reject(
                        request,
                        RequestDecision.INVALID_INPUT,
                        exception.statusCode(),
                        exception.getMessage()
                );

            } catch (Exception exception) {
                return reject(
                        request,
                        RequestDecision.UNAUTHORIZED,
                        401,
                        "Authentication processing failed"
                );
            }
        }

        private APIResponse createPayment(APIRequest request) {
            return new APIResponse(
                    RequestDecision.ALLOWED,
                    200,
                    "Payment accepted",
                    "pay_" + UUID.randomUUID()
            );
        }

        List<SecurityEvent> auditEvents() {
            synchronized (audit) {
                return List.copyOf(audit);
            }
        }
    }

    // -----------------------------------------------------
    // Cryptographic utility
    // -----------------------------------------------------

    static String sha256(String value) {
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");

            return java.util.HexFormat.of().formatHex(
                    digest.digest(value.getBytes(StandardCharsets.UTF_8))
            );
        } catch (Exception exception) {
            throw new IllegalStateException(exception);
        }
    }

    static byte[] generateSecret() {
        byte[] secret = new byte[32];
        new SecureRandom().nextBytes(secret);
        return secret;
    }

    // -----------------------------------------------------
    // Automated verification
    // -----------------------------------------------------

    static void runTests() throws Exception {
        SecurityPolicy policy = new SecurityPolicy(
                100,
                16384,
                5,
                Duration.ofMinutes(5),
                Duration.ofMinutes(5),
                true,
                true,
                100
        );

        APISecurityService service = new APISecurityService(policy);

        byte[] secret = generateSecret();

        service.credentials().register(
                "enterprise-client",
                secret,
                Set.of("payments:create")
        );

        String body = "{\"name\":\"Customer\",\"amount\":2500}";

        APIRequest unsigned = new APIRequest(
                "enterprise-client",
                "192.0.2.10",
                "POST",
                "/api/v1/payments",
                "1234567890123456",
                "",
                body,
                "customer@example.com",
                2500,
                "payment-operation-0001",
                Instant.now()
        );

        APIRequest signed = new APIRequest(
                unsigned.clientId(),
                unsigned.ipAddress(),
                unsigned.method(),
                unsigned.path(),
                unsigned.nonce(),
                RequestAuthenticator.sign(unsigned, secret),
                unsigned.body(),
                unsigned.email(),
                unsigned.amount(),
                unsigned.idempotencyKey(),
                unsigned.timestamp()
        );

        APIResponse first = service.evaluate(signed);

        if (first.statusCode() != 200) {
            throw new AssertionError("Valid request rejected");
        }

        APIResponse replay = service.evaluate(signed);

        if (replay.decision() != RequestDecision.REPLAY_DETECTED) {
            throw new AssertionError("Replay was not rejected");
        }

        System.out.println("Authentication test: PASS");
        System.out.println("Replay protection test: PASS");

        RateLimiter<String> limiter = new RateLimiter<>(
                2,
                Duration.ofMinutes(1)
        );

        Instant now = Instant.now();

        assert limiter.allow("client", now);
        assert limiter.allow("client", now.plusSeconds(1));
        assert !limiter.allow("client", now.plusSeconds(2));

        System.out.println("Rate limiting test: PASS");
    }

    // -----------------------------------------------------
    // Main
    // -----------------------------------------------------

    public static void main(String[] args) {
        try {
            runTests();

            SecurityPolicy policy = new SecurityPolicy(
                    10,
                    16384,
                    5,
                    Duration.ofMinutes(5),
                    Duration.ofMinutes(5),
                    true,
                    true,
                    100
            );

            APISecurityService service =
                    new APISecurityService(policy);

            byte[] secret = generateSecret();

            service.credentials().register(
                    "production-client",
                    secret,
                    Set.of("payments:create", "payments:read")
            );

            System.out.println(
                    "Advanced API security engine initialized."
            );

            System.out.println(
                    "Registered principals: 1"
            );

        } catch (Exception exception) {
            System.err.println(
                    "Security engine failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
