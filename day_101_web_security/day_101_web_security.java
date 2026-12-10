import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;
import java.util.regex.Pattern;

/*
 * Web Security Enterprise Policy Platform
 *
 * Java 17
 *
 * Security domains:
 * XSS, CSRF, SQL injection, CORS, clickjacking,
 * HTTP security headers, request validation,
 * session lifecycle, and security auditing.
 *
 * Standard Java library only.
 */

public class WebSecurityEnterprise {

    // ========================================================
    // Domain Types
    // ========================================================

    enum Threat {
        XSS,
        CSRF,
        SQL_INJECTION,
        CORS,
        CLICKJACKING,
        SECURITY_HEADERS
    }

    enum Decision {
        ALLOW,
        BLOCK,
        VALIDATION_REQUIRED
    }

    enum RequestMethod {
        GET,
        HEAD,
        OPTIONS,
        POST,
        PUT,
        PATCH,
        DELETE
    }

    enum SessionState {
        ACTIVE,
        REVOKED,
        EXPIRED
    }

    record SecurityDecision(
        Decision decision,
        Threat threat,
        String reason
    ) {
        SecurityDecision {
            Objects.requireNonNull(decision);
            Objects.requireNonNull(threat);
            Objects.requireNonNull(reason);
        }
    }

    record AuditEvent(
        long id,
        Instant timestamp,
        Threat threat,
        Decision decision,
        String description,
        String origin
    ) {}

    // ========================================================
    // Custom Exceptions
    // ========================================================

    static class SecurityException extends RuntimeException {
        SecurityException(String message) {
            super(message);
        }
    }

    static class ValidationException extends SecurityException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class AuthorizationException extends SecurityException {
        AuthorizationException(String message) {
            super(message);
        }
    }

    // ========================================================
    // Immutable Configuration
    // ========================================================

    record SecurityConfiguration(
        Set<String> allowedOrigins,
        Set<RequestMethod> allowedMethods,
        Duration sessionTimeout,
        int maximumInputLength,
        boolean requireCSRF,
        boolean denyFraming
    ) {
        SecurityConfiguration {
            allowedOrigins = Set.copyOf(allowedOrigins);
            allowedMethods = Set.copyOf(allowedMethods);

            if (sessionTimeout.isNegative() ||
                sessionTimeout.isZero()) {
                throw new ValidationException("Invalid session timeout.");
            }

            if (maximumInputLength < 1 ||
                maximumInputLength > 1000000) {
                throw new ValidationException("Invalid input limit.");
            }
        }

        static SecurityConfiguration standard() {
            return new SecurityConfiguration(
                Set.of(
                    "https://app.example.com",
                    "https://admin.example.com"
                ),
                Set.of(
                    RequestMethod.GET,
                    RequestMethod.HEAD,
                    RequestMethod.OPTIONS,
                    RequestMethod.POST,
                    RequestMethod.PUT,
                    RequestMethod.PATCH,
                    RequestMethod.DELETE
                ),
                Duration.ofMinutes(30),
                2000,
                true,
                true
            );
        }
    }

    // ========================================================
    // Input Validation
    // ========================================================

    static final class InputValidator {

        private static final Pattern IDENTIFIER =
            Pattern.compile("[1-9][0-9]{0,17}");

        static String text(String value, int maximum) {
            if (value == null) {
                throw new ValidationException("Input cannot be null.");
            }

            if (value.length() > maximum ||
                value.indexOf('\0') >= 0) {
                throw new ValidationException("Invalid input.");
            }

            return value;
        }

        static long identifier(String value) {
            if (value == null ||
                !IDENTIFIER.matcher(value).matches()) {
                throw new ValidationException("Invalid identifier.");
            }

            return Long.parseLong(value);
        }

        static String origin(String value) {
            try {
                URI uri = URI.create(value);

                if (
                    !"https".equalsIgnoreCase(uri.getScheme()) ||
                    uri.getHost() == null ||
                    uri.getRawUserInfo() != null ||
                    (uri.getPort() != -1 && uri.getPort() != 443) ||
                    (uri.getRawPath() != null &&
                     !uri.getRawPath().isEmpty() &&
                     !uri.getRawPath().equals("/")) ||
                    uri.getRawQuery() != null ||
                    uri.getRawFragment() != null
                ) {
                    throw new ValidationException("Invalid HTTPS origin.");
                }

                return uri.getScheme().toLowerCase() +
                    "://" + uri.getRawAuthority().toLowerCase();

            } catch (IllegalArgumentException exception) {
                throw new ValidationException("Malformed origin.");
            }
        }
    }

    // ========================================================
    // XSS Protection Service
    // ========================================================

    static final class XSSService {

        static String escapeHTML(String input) {
            String value = InputValidator.text(input, 2000);

            StringBuilder output = new StringBuilder(value.length());

            for (char character : value.toCharArray()) {
                switch (character) {
                    case '&' -> output.append("&amp;");
                    case '<' -> output.append("&lt;");
                    case '>' -> output.append("&gt;");
                    case '"' -> output.append("&quot;");
                    case '\'' -> output.append("&#x27;");
                    default -> output.append(character);
                }
            }

            return output.toString();
        }

        static String renderComment(
            String username,
            String comment
        ) {
            return "<article><strong>" +
                escapeHTML(username) +
                "</strong><p>" +
                escapeHTML(comment) +
                "</p></article>";
        }
    }

    // ========================================================
    // CSRF Session Management
    // ========================================================

    record UserSession(
        String sessionId,
        String csrfToken,
        long userId,
        Instant createdAt
    ) {}

    static final class SessionService {

        private final Map<String, UserSession> sessions =
            new ConcurrentHashMap<>();

        private final SecureRandom random = new SecureRandom();
        private final Duration timeout;

        SessionService(Duration timeout) {
            this.timeout = timeout;
        }

        private String randomToken() {
            byte[] bytes = new byte[32];
            random.nextBytes(bytes);

            return java.util.HexFormat.of().formatHex(bytes);
        }

        UserSession create(long userId) {
            if (userId <= 0) {
                throw new ValidationException("Invalid user.");
            }

            UserSession session = new UserSession(
                randomToken(),
                randomToken(),
                userId,
                Instant.now()
            );

            sessions.put(session.sessionId(), session);

            return session;
        }

        boolean verify(String sessionId, String suppliedToken) {
            UserSession session = sessions.get(sessionId);

            if (session == null) {
                throw new AuthorizationException("Session not found.");
            }

            if (session.createdAt().plus(timeout).isBefore(Instant.now())) {
                sessions.remove(sessionId, session);
                throw new AuthorizationException("Session expired.");
            }

            if (suppliedToken == null) {
                throw new AuthorizationException("CSRF token required.");
            }

            byte[] expected = session.csrfToken().getBytes(
                StandardCharsets.UTF_8
            );

            byte[] supplied = suppliedToken.getBytes(
                StandardCharsets.UTF_8
            );

            if (!MessageDigest.isEqual(expected, supplied)) {
                throw new AuthorizationException("CSRF token mismatch.");
            }

            return true;
        }

        boolean revoke(String sessionId) {
            return sessions.remove(sessionId) != null;
        }

        int activeSessions() {
            return sessions.size();
        }
    }

    // ========================================================
    // SQL Injection Protection
    // ========================================================

    record QueryDefinition(
        String statement,
        List<Object> parameters
    ) {
        QueryDefinition {
            Objects.requireNonNull(statement);
            parameters = List.copyOf(parameters);
        }
    }

    static final class UserRepository {

        private final Map<Long, Map<String, Object>> users =
            new ConcurrentHashMap<>();

        UserRepository() {
            users.put(1L, Map.of(
                "id", 1L,
                "username", "alice",
                "email", "alice@example.com"
            ));

            users.put(2L, Map.of(
                "id", 2L,
                "username", "bob",
                "email", "bob@example.com"
            ));
        }

        Optional<Map<String, Object>> findById(String id) {
            long identifier = InputValidator.identifier(id);

            return Optional.ofNullable(users.get(identifier));
        }

        Optional<Map<String, Object>> findByUsername(String username) {
            String validated = InputValidator.text(username, 100);

            return users.values().stream()
                .filter(user -> user.get("username").equals(validated))
                .findFirst();
        }

        QueryDefinition buildLookupQuery(String username) {
            String validated = InputValidator.text(username, 100);

            return new QueryDefinition(
                "SELECT id, username, email FROM users WHERE username = ?",
                List.of(validated)
            );
        }
    }

    // ========================================================
    // CORS Policy
    // ========================================================

    static final class CORSPolicy {

        private final SecurityConfiguration configuration;

        CORSPolicy(SecurityConfiguration configuration) {
            this.configuration = configuration;
        }

        Map<String, String> evaluate(
            String origin,
            RequestMethod method
        ) {
            String normalized = InputValidator.origin(origin);

            if (!configuration.allowedOrigins().contains(normalized)) {
                throw new AuthorizationException("CORS origin denied.");
            }

            if (!configuration.allowedMethods().contains(method)) {
                throw new AuthorizationException("CORS method denied.");
            }

            Map<String, String> headers = new HashMap<>();

            headers.put(
                "Access-Control-Allow-Origin",
                normalized
            );

            headers.put(
                "Access-Control-Allow-Methods",
                "GET, POST, PUT, PATCH, DELETE"
            );

            headers.put(
                "Access-Control-Allow-Headers",
                "Content-Type, X-CSRF-Token"
            );

            headers.put(
                "Access-Control-Allow-Credentials",
                "true"
            );

            headers.put("Access-Control-Max-Age", "600");
            headers.put("Vary", "Origin");

            return Map.copyOf(headers);
        }
    }

    // ========================================================
    // Clickjacking Protection
    // ========================================================

    static final class ClickjackingPolicy {

        Map<String, String> evaluate(boolean embedded) {
            if (embedded) {
                throw new AuthorizationException(
                    "Embedding this application is prohibited."
                );
            }

            return Map.of(
                "X-Frame-Options", "DENY",
                "Content-Security-Policy", "frame-ancestors 'none'"
            );
        }
    }

    // ========================================================
    // HTTP Security Headers
    // ========================================================

    static final class SecurityHeaderPolicy {

        Map<String, String> build() {
            Map<String, String> headers = new HashMap<>();

            headers.put(
                "Content-Security-Policy",
                "default-src 'self'; " +
                "script-src 'self'; " +
                "style-src 'self'; " +
                "img-src 'self' data:; " +
                "object-src 'none'; " +
                "base-uri 'self'; " +
                "form-action 'self'; " +
                "frame-ancestors 'none'"
            );

            headers.put(
                "Strict-Transport-Security",
                "max-age=31536000; includeSubDomains"
            );

            headers.put("X-Content-Type-Options", "nosniff");
            headers.put("X-Frame-Options", "DENY");

            headers.put(
                "Referrer-Policy",
                "strict-origin-when-cross-origin"
            );

            headers.put(
                "Permissions-Policy",
                "camera=(), microphone=(), geolocation=()"
            );

            headers.put(
                "Cross-Origin-Opener-Policy",
                "same-origin"
            );

            headers.put(
                "Cross-Origin-Resource-Policy",
                "same-origin"
            );

            headers.put("Cache-Control", "no-store");

            return Collections.unmodifiableMap(headers);
        }
    }

    // ========================================================
    // HTTP Request Domain
    // ========================================================

    record WebRequest(
        RequestMethod method,
        String origin,
        String sessionId,
        String csrfToken,
        boolean cookieAuthentication,
        boolean framed,
        String content
    ) {}

    // ========================================================
    // Audit Service
    // ========================================================

    static final class AuditService {

        private final AtomicLong sequence = new AtomicLong();

        private final List<AuditEvent> events =
            Collections.synchronizedList(new ArrayList<>());

        void record(
            Threat threat,
            Decision decision,
            String description,
            String origin
        ) {
            events.add(new AuditEvent(
                sequence.incrementAndGet(),
                Instant.now(),
                threat,
                decision,
                description,
                origin == null ? "unknown" : origin
            ));
        }

        List<AuditEvent> snapshot() {
            synchronized (events) {
                return List.copyOf(events);
            }
        }

        long blockedCount() {
            synchronized (events) {
                return events.stream()
                    .filter(event -> event.decision() == Decision.BLOCK)
                    .count();
            }
        }
    }

    // ========================================================
    // Enterprise Security Evaluation Service
    // ========================================================

    static final class SecurityEvaluationService {

        private final SecurityConfiguration configuration;
        private final SessionService sessions;
        private final CORSPolicy cors;
        private final ClickjackingPolicy clickjacking;
        private final SecurityHeaderPolicy headers;
        private final AuditService audit;

        SecurityEvaluationService(
            SecurityConfiguration configuration,
            SessionService sessions,
            AuditService audit
        ) {
            this.configuration = configuration;
            this.sessions = sessions;
            this.audit = audit;

            this.cors = new CORSPolicy(configuration);
            this.clickjacking = new ClickjackingPolicy();
            this.headers = new SecurityHeaderPolicy();
        }

        SecurityDecision evaluate(WebRequest request) {

            try {
                InputValidator.text(
                    request.content(),
                    configuration.maximumInputLength()
                );

                if (
                    configuration.denyFraming() &&
                    request.framed()
                ) {
                    throw new AuthorizationException(
                        "Clickjacking policy violation."
                    );
                }

                if (
                    configuration.requireCSRF() &&
                    request.cookieAuthentication() &&
                    request.method() != RequestMethod.GET &&
                    request.method() != RequestMethod.HEAD &&
                    request.method() != RequestMethod.OPTIONS
                ) {
                    sessions.verify(
                        request.sessionId(),
                        request.csrfToken()
                    );
                }

                if (request.origin() != null &&
                    !request.origin().isBlank()) {
                    cors.evaluate(
                        request.origin(),
                        request.method()
                    );
                }

                SecurityDecision result = new SecurityDecision(
                    Decision.ALLOW,
                    Threat.SECURITY_HEADERS,
                    "Request passed security evaluation."
                );

                audit.record(
                    result.threat(),
                    result.decision(),
                    result.reason(),
                    request.origin()
                );

                return result;

            } catch (SecurityException exception) {
                Threat threat = request.framed()
                    ? Threat.CLICKJACKING
                    : request.cookieAuthentication()
                        ? Threat.CSRF
                        : Threat.CORS;

                SecurityDecision result = new SecurityDecision(
                    Decision.BLOCK,
                    threat,
                    exception.getMessage()
                );

                audit.record(
                    result.threat(),
                    result.decision(),
                    result.reason(),
                    request.origin()
                );

                return result;
            }
        }

        Map<String, String> responseHeaders() {
            Map<String, String> result = new HashMap<>(
                headers.build()
            );

            result.putAll(clickjacking.evaluate(false));

            return Map.copyOf(result);
        }
    }

    // ========================================================
    // Automated Tests
    // ========================================================

    static void runTests() {

        String escaped = XSSService.escapeHTML(
            "<script>alert(1)</script>"
        );

        if (escaped.contains("<script>")) {
            throw new AssertionError("XSS escaping failed.");
        }

        if (!escaped.contains("&lt;script&gt;")) {
            throw new AssertionError("XSS output incorrect.");
        }

        UserRepository repository = new UserRepository();

        if (repository.findByUsername("alice").isEmpty()) {
            throw new AssertionError("User lookup failed.");
        }

        if (repository.findByUsername("' OR 1=1 --").isPresent()) {
            throw new AssertionError("SQL injection simulation failed.");
        }

        QueryDefinition query =
            repository.buildLookupQuery("alice");

        if (!query.statement().contains("?")) {
            throw new AssertionError("Query is not parameterized.");
        }

        SecurityConfiguration configuration =
            SecurityConfiguration.standard();

        CORSPolicy cors = new CORSPolicy(configuration);

        if (cors.evaluate(
            "https://app.example.com",
            RequestMethod.GET
        ).isEmpty()) {
            throw new AssertionError("CORS evaluation failed.");
        }

        boolean blocked = false;

        try {
            cors.evaluate(
                "https://attacker.example",
                RequestMethod.GET
            );
        } catch (AuthorizationException exception) {
            blocked = true;
        }

        if (!blocked) {
            throw new AssertionError("Unauthorized origin accepted.");
        }

        SessionService sessionService =
            new SessionService(Duration.ofMinutes(30));

        UserSession session = sessionService.create(100);

        if (!sessionService.verify(
            session.sessionId(),
            session.csrfToken()
        )) {
            throw new AssertionError("CSRF validation failed.");
        }

        SecurityHeaderPolicy policy = new SecurityHeaderPolicy();

        if (!policy.build().containsKey("Content-Security-Policy")) {
            throw new AssertionError("CSP missing.");
        }

        if (!policy.build().containsKey("X-Frame-Options")) {
            throw new AssertionError("Frame protection missing.");
        }

        System.out.println("All Java 17 security tests passed.");
    }

    // ========================================================
    // Enterprise Demonstration
    // ========================================================

    public static void main(String[] args) {

        try {
            runTests();

            SecurityConfiguration configuration =
                SecurityConfiguration.standard();

            SessionService sessions = new SessionService(
                configuration.sessionTimeout()
            );

            AuditService audit = new AuditService();

            SecurityEvaluationService security =
                new SecurityEvaluationService(
                    configuration,
                    sessions,
                    audit
                );

            UserSession session = sessions.create(101);

            List<WebRequest> requests = List.of(
                new WebRequest(
                    RequestMethod.GET,
                    "https://app.example.com",
                    null,
                    null,
                    false,
                    false,
                    "public resource"
                ),
                new WebRequest(
                    RequestMethod.POST,
                    "https://app.example.com",
                    session.sessionId(),
                    "invalid-token",
                    true,
                    false,
                    "transfer request"
                ),
                new WebRequest(
                    RequestMethod.GET,
                    "https://app.example.com",
                    null,
                    null,
                    false,
                    true,
                    "embedded page"
                ),
                new WebRequest(
                    RequestMethod.GET,
                    "https://attacker.example",
                    null,
                    null,
                    false,
                    false,
                    "cross-origin request"
                )
            );

            System.out.println("\nENTERPRISE SECURITY EVALUATION");

            for (WebRequest request : requests) {
                SecurityDecision decision =
                    security.evaluate(request);

                System.out.println(
                    decision.decision() +
                    " | " +
                    decision.threat() +
                    " | " +
                    decision.reason()
                );
            }

            System.out.println("\nHTTP RESPONSE HEADERS");

            security.responseHeaders().forEach(
                (key, value) ->
                    System.out.println(key + ": " + value)
            );

            System.out.println("\nAUDIT REPORT");

            audit.snapshot().forEach(System.out::println);

            System.out.println(
                "Blocked events: " + audit.blockedCount()
            );

        } catch (RuntimeException exception) {
            System.err.println(
                "Security platform failure: " + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
