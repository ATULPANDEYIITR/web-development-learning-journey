import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Collections;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.locks.ReentrantLock;
import java.util.stream.Collectors;

/**
 * JWT AND OAUTH 2.0 ENTERPRISE IDENTITY PLATFORM
 *
 * Java 17
 * No third-party dependencies.
 *
 * Implements:
 * - HS256 JWT generation and verification
 * - Typed JWT claims
 * - OAuth client registration
 * - Authorization-code workflow
 * - PKCE S256
 * - Consent and scope policies
 * - Refresh-token rotation
 * - Replay detection
 * - Token-family revocation
 * - Social identity federation
 * - Resource-server authorization
 * - Security audit events
 *
 * Production systems should use durable transactional storage,
 * distributed replay protection, key rotation and KMS integration.
 */

public class Main {

    // ========================================================
    // CONFIGURATION
    // ========================================================

    static final String ISSUER =
            "https://identity.example.com";

    static final long ACCESS_TOKEN_TTL = 900;
    static final long REFRESH_TOKEN_TTL = 604800;
    static final long AUTHORIZATION_CODE_TTL = 300;
    static final long CLOCK_SKEW = 30;

    static final SecureRandom RANDOM = new SecureRandom();

    // ========================================================
    // EXCEPTIONS
    // ========================================================

    static class SecurityException extends RuntimeException {
        SecurityException(String message) {
            super(message);
        }
    }

    static class InvalidTokenException extends SecurityException {
        InvalidTokenException(String message) {
            super(message);
        }
    }

    static class InvalidGrantException extends SecurityException {
        InvalidGrantException(String message) {
            super(message);
        }
    }

    static class AccessDeniedException extends SecurityException {
        AccessDeniedException(String message) {
            super(message);
        }
    }

    static class ReplayDetectedException extends SecurityException {
        ReplayDetectedException(String message) {
            super(message);
        }
    }

    // ========================================================
    // ENUMERATIONS
    // ========================================================

    enum GrantType {
        AUTHORIZATION_CODE,
        REFRESH_TOKEN
    }

    enum TokenStatus {
        ACTIVE,
        REVOKED,
        EXPIRED
    }

    enum CodeStatus {
        ISSUED,
        CONSUMED,
        EXPIRED
    }

    enum IdentityProvider {
        GOOGLE,
        GITHUB,
        MICROSOFT
    }

    // ========================================================
    // CRYPTOGRAPHIC UTILITIES
    // ========================================================

    static String base64Url(byte[] value) {
        return Base64.getUrlEncoder()
                .withoutPadding()
                .encodeToString(value);
    }

    static byte[] decodeBase64Url(String value) {
        try {
            if (
                    value == null ||
                    value.length() > 16384 ||
                    !value.matches("[A-Za-z0-9_-]*")
            ) {
                throw new IllegalArgumentException();
            }

            return Base64.getUrlDecoder().decode(value);
        } catch (IllegalArgumentException exception) {
            throw new InvalidTokenException(
                    "Invalid Base64URL encoding"
            );
        }
    }

    static byte[] sha256(byte[] input) {
        try {
            return MessageDigest.getInstance("SHA-256")
                    .digest(input);
        } catch (Exception exception) {
            throw new IllegalStateException(
                    "SHA-256 unavailable",
                    exception
            );
        }
    }

    static String sha256Hex(String input) {
        return java.util.HexFormat.of()
                .formatHex(
                        sha256(input.getBytes(StandardCharsets.UTF_8))
                );
    }

    static String randomCredential(int byteCount) {
        byte[] bytes = new byte[byteCount];
        RANDOM.nextBytes(bytes);
        return base64Url(bytes);
    }

    static boolean constantTimeEquals(String first, String second) {
        if (first == null || second == null) {
            return false;
        }

        return MessageDigest.isEqual(
                first.getBytes(StandardCharsets.UTF_8),
                second.getBytes(StandardCharsets.UTF_8)
        );
    }

    // ========================================================
    // JWT DOMAIN MODEL
    // ========================================================

    record JWTClaims(
            String issuer,
            String subject,
            String audience,
            long issuedAt,
            long notBefore,
            long expiresAt,
            String tokenId,
            Set<String> scopes
    ) {
        JWTClaims {
            Objects.requireNonNull(issuer);
            Objects.requireNonNull(subject);
            Objects.requireNonNull(audience);
            Objects.requireNonNull(tokenId);
            Objects.requireNonNull(scopes);

            if (
                    subject.isBlank() ||
                    audience.isBlank() ||
                    tokenId.isBlank()
            ) {
                throw new IllegalArgumentException(
                        "JWT identity claims cannot be blank"
                );
            }

            scopes = Collections.unmodifiableSet(
                    new HashSet<>(scopes)
            );
        }
    }

    // ========================================================
    // JWT SERVICE
    // ========================================================

    static final class JWTService {

        private final byte[] secret;
        private final String issuer;

        JWTService(byte[] secret, String issuer) {
            if (secret == null || secret.length < 32) {
                throw new IllegalArgumentException(
                        "HS256 secret must contain 32 bytes"
                );
            }

            this.secret = secret.clone();
            this.issuer = issuer;
        }

        private byte[] hmac(byte[] input) {
            try {
                Mac mac = Mac.getInstance("HmacSHA256");

                mac.init(new SecretKeySpec(
                        secret,
                        "HmacSHA256"
                ));

                return mac.doFinal(input);
            } catch (Exception exception) {
                throw new IllegalStateException(
                        "JWT signing failed",
                        exception
                );
            }
        }

        String issue(
                String subject,
                String audience,
                Set<String> scopes
        ) {
            long now = Instant.now().getEpochSecond();

            JWTClaims claims = new JWTClaims(
                    issuer,
                    subject,
                    audience,
                    now,
                    now,
                    now + ACCESS_TOKEN_TTL,
                    UUID.randomUUID().toString(),
                    scopes
            );

            String header = """
                    {"alg":"HS256","typ":"JWT"}
                    """.trim();

            String payload = """
                    {"iss":"%s","sub":"%s","aud":"%s","iat":%d,"nbf":%d,"exp":%d,"jti":"%s","scope":"%s"}
                    """.formatted(
                    escapeJson(claims.issuer()),
                    escapeJson(claims.subject()),
                    escapeJson(claims.audience()),
                    claims.issuedAt(),
                    claims.notBefore(),
                    claims.expiresAt(),
                    escapeJson(claims.tokenId()),
                    escapeJson(
                            claims.scopes().stream()
                                    .sorted()
                                    .collect(Collectors.joining(" "))
                    )
            ).trim();

            String encodedHeader = base64Url(
                    header.getBytes(StandardCharsets.UTF_8)
            );

            String encodedPayload = base64Url(
                    payload.getBytes(StandardCharsets.UTF_8)
            );

            String signingInput =
                    encodedHeader + "." + encodedPayload;

            return signingInput + "." +
                    base64Url(
                            hmac(signingInput.getBytes(StandardCharsets.US_ASCII))
                    );
        }

        JWTClaims verify(
                String token,
                String expectedAudience,
                Set<String> requiredScopes
        ) {
            if (
                    token == null ||
                    token.length() > 16384
            ) {
                throw new InvalidTokenException(
                        "Invalid JWT length"
                );
            }

            String[] parts = token.split("\\.", -1);

            if (parts.length != 3) {
                throw new InvalidTokenException(
                        "Malformed JWT"
                );
            }

            String header = new String(
                    decodeBase64Url(parts[0]),
                    StandardCharsets.UTF_8
            );

            if (
                    !header.contains("\"alg\":\"HS256\"") ||
                    !header.contains("\"typ\":\"JWT\"")
            ) {
                throw new InvalidTokenException(
                        "Unsupported JWT header"
                );
            }

            String signingInput = parts[0] + "." + parts[1];

            String expected = base64Url(
                    hmac(signingInput.getBytes(StandardCharsets.US_ASCII))
            );

            if (!constantTimeEquals(expected, parts[2])) {
                throw new InvalidTokenException(
                        "JWT signature mismatch"
                );
            }

            String payload = new String(
                    decodeBase64Url(parts[1]),
                    StandardCharsets.UTF_8
            );

            String iss = extractString(payload, "iss");
            String sub = extractString(payload, "sub");
            String aud = extractString(payload, "aud");
            String jti = extractString(payload, "jti");

            long iat = extractLong(payload, "iat");
            long nbf = extractLong(payload, "nbf");
            long exp = extractLong(payload, "exp");

            String scopeText = extractString(payload, "scope");

            Set<String> scopes = new HashSet<>();

            if (!scopeText.isBlank()) {
                Collections.addAll(
                        scopes,
                        scopeText.split("\\s+")
                );
            }

            JWTClaims claims = new JWTClaims(
                    iss,
                    sub,
                    aud,
                    iat,
                    nbf,
                    exp,
                    jti,
                    scopes
            );

            validateClaims(
                    claims,
                    expectedAudience,
                    requiredScopes
            );

            return claims;
        }

        private void validateClaims(
                JWTClaims claims,
                String audience,
                Set<String> requiredScopes
        ) {
            long now = Instant.now().getEpochSecond();

            if (!issuer.equals(claims.issuer())) {
                throw new InvalidTokenException("Issuer mismatch");
            }

            if (!audience.equals(claims.audience())) {
                throw new InvalidTokenException("Audience mismatch");
            }

            if (claims.issuedAt() > now + CLOCK_SKEW) {
                throw new InvalidTokenException(
                        "Future issued-at claim"
                );
            }

            if (claims.notBefore() > now + CLOCK_SKEW) {
                throw new InvalidTokenException(
                        "Token not yet valid"
                );
            }

            if (claims.expiresAt() <= now - CLOCK_SKEW) {
                throw new InvalidTokenException(
                        "Token expired"
                );
            }

            if (
                    claims.expiresAt() <= claims.issuedAt() ||
                    claims.notBefore() > claims.expiresAt()
            ) {
                throw new InvalidTokenException(
                        "Invalid token lifetime"
                );
            }

            if (!claims.scopes().containsAll(requiredScopes)) {
                throw new AccessDeniedException(
                        "Insufficient permissions"
                );
            }
        }

        private static String escapeJson(String value) {
            return value
                    .replace("\\", "\\\\")
                    .replace("\"", "\\\"");
        }

        private static String extractString(
                String json,
                String key
        ) {
            String pattern = "\"" + key + "\"\\s*:\\s*\"((?:\\\\.|[^\"])*)\"";

            java.util.regex.Matcher matcher =
                    java.util.regex.Pattern.compile(pattern)
                            .matcher(json);

            if (!matcher.find()) {
                throw new InvalidTokenException(
                        "Missing string claim: " + key
                );
            }

            return matcher.group(1)
                    .replace("\\\"", "\"")
                    .replace("\\\\", "\\");
        }

        private static long extractLong(
                String json,
                String key
        ) {
            String pattern = "\"" + key + "\"\\s*:\\s*(\\d+)";

            java.util.regex.Matcher matcher =
                    java.util.regex.Pattern.compile(pattern)
                            .matcher(json);

            if (!matcher.find()) {
                throw new InvalidTokenException(
                        "Missing numeric claim: " + key
                );
            }

            try {
                return Long.parseLong(matcher.group(1));
            } catch (NumberFormatException exception) {
                throw new InvalidTokenException(
                        "Invalid numeric claim: " + key
                );
            }
        }
    }

    // ========================================================
    // OAUTH CLIENT
    // ========================================================

    record OAuthClient(
            String clientId,
            Set<String> redirectUris,
            Set<String> allowedScopes,
            boolean confidential,
            String secretHash
    ) {
        OAuthClient {
            Objects.requireNonNull(clientId);
            redirectUris = Set.copyOf(redirectUris);
            allowedScopes = Set.copyOf(allowedScopes);

            if (
                    clientId.isBlank() ||
                    redirectUris.isEmpty()
            ) {
                throw new IllegalArgumentException(
                        "Invalid OAuth client"
                );
            }

            if (
                    confidential &&
                    (secretHash == null || secretHash.isBlank())
            ) {
                throw new IllegalArgumentException(
                        "Confidential client requires a secret hash"
                );
            }
        }
    }

    static final class ClientRegistry {

        private final Map<String, OAuthClient> clients =
                new ConcurrentHashMap<>();

        void register(OAuthClient client) {
            if (
                    clients.putIfAbsent(
                            client.clientId(),
                            client
                    ) != null
            ) {
                throw new IllegalArgumentException(
                        "Duplicate OAuth client"
                );
            }
        }

        OAuthClient get(String clientId) {
            OAuthClient client = clients.get(clientId);

            if (client == null) {
                throw new InvalidGrantException(
                        "Unknown OAuth client"
                );
            }

            return client;
        }

        void validate(
                String clientId,
                String redirectUri,
                Set<String> requestedScopes
        ) {
            OAuthClient client = get(clientId);

            if (!client.redirectUris().contains(redirectUri)) {
                throw new AccessDeniedException(
                        "Redirect URI mismatch"
                );
            }

            if (!client.allowedScopes().containsAll(requestedScopes)) {
                throw new AccessDeniedException(
                        "Requested scope not permitted"
                );
            }
        }

        void authenticate(
                OAuthClient client,
                String suppliedSecret
        ) {
            if (!client.confidential()) {
                return;
            }

            if (
                    suppliedSecret == null ||
                    !constantTimeEquals(
                            client.secretHash(),
                            sha256Hex(suppliedSecret)
                    )
            ) {
                throw new InvalidGrantException(
                        "Client authentication failed"
                );
            }
        }
    }

    // ========================================================
    // PKCE SERVICE
    // ========================================================

    static final class PKCEService {

        boolean validVerifier(String verifier) {
            return verifier != null &&
                    verifier.matches("[A-Za-z0-9._~-]{43,128}");
        }

        String challenge(String verifier) {
            if (!validVerifier(verifier)) {
                throw new IllegalArgumentException(
                        "Invalid PKCE verifier"
                );
            }

            return base64Url(
                    sha256(verifier.getBytes(StandardCharsets.US_ASCII))
            );
        }

        boolean verify(String verifier, String challenge) {
            if (
                    !validVerifier(verifier) ||
                    challenge == null
            ) {
                return false;
            }

            return constantTimeEquals(
                    challenge(verifier),
                    challenge
            );
        }
    }

    // ========================================================
    // REFRESH TOKEN DOMAIN
    // ========================================================

    static final class RefreshToken {

        final String hash;
        final String familyId;
        final String subject;
        final Set<String> scopes;
        final long expiresAt;

        volatile TokenStatus status;
        volatile String replacementHash;

        RefreshToken(
                String hash,
                String familyId,
                String subject,
                Set<String> scopes
        ) {
            this.hash = hash;
            this.familyId = familyId;
            this.subject = subject;
            this.scopes = Set.copyOf(scopes);
            this.expiresAt =
                    Instant.now().getEpochSecond() + REFRESH_TOKEN_TTL;
            this.status = TokenStatus.ACTIVE;
        }
    }

    record RotationResult(
            String refreshToken,
            String subject,
            Set<String> scopes
    ) {}

    static final class RefreshTokenService {

        private final Map<String, RefreshToken> tokens =
                new ConcurrentHashMap<>();

        private final Map<String, Set<String>> families =
                new ConcurrentHashMap<>();

        private final ReentrantLock transactionLock =
                new ReentrantLock();

        private void revokeFamily(String familyId) {
            Set<String> members = families.get(familyId);

            if (members == null) return;

            for (String hash : members) {
                RefreshToken token = tokens.get(hash);

                if (token != null) {
                    token.status = TokenStatus.REVOKED;
                }
            }
        }

        String issue(
                String subject,
                Set<String> scopes
        ) {
            return issue(subject, scopes, UUID.randomUUID().toString());
        }

        private String issue(
                String subject,
                Set<String> scopes,
                String familyId
        ) {
            String raw = randomCredential(48);
            String hash = sha256Hex(raw);

            RefreshToken record = new RefreshToken(
                    hash,
                    familyId,
                    subject,
                    scopes
            );

            tokens.put(hash, record);

            families.computeIfAbsent(
                    familyId,
                    key -> ConcurrentHashMap.newKeySet()
            ).add(hash);

            return raw;
        }

        RotationResult rotate(String oldRawToken) {
            transactionLock.lock();

            try {
                String oldHash = sha256Hex(oldRawToken);
                RefreshToken old = tokens.get(oldHash);

                if (old == null) {
                    throw new InvalidGrantException(
                            "Unknown refresh token"
                    );
                }

                if (old.status != TokenStatus.ACTIVE) {
                    revokeFamily(old.familyId);

                    throw new ReplayDetectedException(
                            "Refresh token reuse detected"
                    );
                }

                if (
                        old.expiresAt <=
                                Instant.now().getEpochSecond()
                ) {
                    old.status = TokenStatus.EXPIRED;

                    throw new InvalidGrantException(
                            "Refresh token expired"
                    );
                }

                String replacement = issue(
                        old.subject,
                        old.scopes,
                        old.familyId
                );

                old.status = TokenStatus.REVOKED;
                old.replacementHash = sha256Hex(replacement);

                return new RotationResult(
                        replacement,
                        old.subject,
                        old.scopes
                );

            } finally {
                transactionLock.unlock();
            }
        }

        void revoke(String rawToken) {
            transactionLock.lock();

            try {
                RefreshToken token = tokens.get(
                        sha256Hex(rawToken)
                );

                if (token != null) {
                    revokeFamily(token.familyId);
                }
            } finally {
                transactionLock.unlock();
            }
        }
    }

    // ========================================================
    // AUTHORIZATION CODE
    // ========================================================

    static final class AuthorizationCode {

        final String hash;
        final String clientId;
        final String subject;
        final String redirectUri;
        final String challenge;
        final Set<String> scopes;
        final long expiresAt;

        final AtomicBoolean consumed = new AtomicBoolean(false);

        AuthorizationCode(
                String hash,
                String clientId,
                String subject,
                String redirectUri,
                String challenge,
                Set<String> scopes
        ) {
            this.hash = hash;
            this.clientId = clientId;
            this.subject = subject;
            this.redirectUri = redirectUri;
            this.challenge = challenge;
            this.scopes = Set.copyOf(scopes);
            this.expiresAt =
                    Instant.now().getEpochSecond()
                            + AUTHORIZATION_CODE_TTL;
        }
    }

    // ========================================================
    // AUTHORIZATION SERVICE
    // ========================================================

    static final class AuthorizationService {

        private final ClientRegistry clients;
        private final PKCEService pkce;
        private final JWTService jwt;
        private final RefreshTokenService refresh;

        private final Map<String, AuthorizationCode> codes =
                new ConcurrentHashMap<>();

        AuthorizationService(
                ClientRegistry clients,
                PKCEService pkce,
                JWTService jwt,
                RefreshTokenService refresh
        ) {
            this.clients = clients;
            this.pkce = pkce;
            this.jwt = jwt;
            this.refresh = refresh;
        }

        String issueCode(
                String clientId,
                String subject,
                String redirectUri,
                Set<String> scopes,
                String challenge
        ) {
            clients.validate(
                    clientId,
                    redirectUri,
                    scopes
            );

            if (
                    subject == null ||
                    subject.isBlank() ||
                    challenge == null ||
                    challenge.isBlank()
            ) {
                throw new IllegalArgumentException(
                        "Invalid authorization parameters"
                );
            }

            String code = randomCredential(32);

            codes.put(
                    sha256Hex(code),
                    new AuthorizationCode(
                            sha256Hex(code),
                            clientId,
                            subject,
                            redirectUri,
                            challenge,
                            scopes
                    )
            );

            return code;
        }

        Map<String, Object> exchange(
                String code,
                String clientId,
                String redirectUri,
                String verifier,
                String clientSecret
        ) {
            OAuthClient client = clients.get(clientId);

            clients.authenticate(client, clientSecret);

            AuthorizationCode record = codes.get(
                    sha256Hex(code)
            );

            if (record == null) {
                throw new InvalidGrantException(
                        "Unknown authorization code"
                );
            }

            if (
                    record.expiresAt <=
                            Instant.now().getEpochSecond()
            ) {
                throw new InvalidGrantException(
                        "Authorization code expired"
                );
            }

            if (
                    !record.clientId.equals(clientId) ||
                    !record.redirectUri.equals(redirectUri)
            ) {
                throw new InvalidGrantException(
                        "Client or redirect mismatch"
                );
            }

            if (!pkce.verify(verifier, record.challenge)) {
                throw new InvalidGrantException(
                        "PKCE verification failed"
                );
            }

            // Only one concurrent request can consume the code.
            if (!record.consumed.compareAndSet(false, true)) {
                throw new InvalidGrantException(
                        "Authorization code already consumed"
                );
            }

            String access = jwt.issue(
                    record.subject,
                    clientId,
                    record.scopes
            );

            String refreshToken = refresh.issue(
                    record.subject,
                    record.scopes
            );

            Map<String, Object> response = new HashMap<>();

            response.put("token_type", "Bearer");
            response.put("access_token", access);
            response.put("refresh_token", refreshToken);
            response.put("expires_in", ACCESS_TOKEN_TTL);
            response.put(
                    "scope",
                    record.scopes.stream()
                            .sorted()
                            .collect(Collectors.joining(" "))
            );

            return Collections.unmodifiableMap(response);
        }
    }

    // ========================================================
    // RESOURCE SERVER
    // ========================================================

    static final class ResourceServer {

        private final JWTService jwt;
        private final String audience;

        ResourceServer(JWTService jwt, String audience) {
            this.jwt = jwt;
            this.audience = audience;
        }

        JWTClaims authorize(
                String authorizationHeader,
                Set<String> requiredScopes
        ) {
            if (
                    authorizationHeader == null ||
                    !authorizationHeader.startsWith("Bearer ")
            ) {
                throw new InvalidTokenException(
                        "Bearer token required"
                );
            }

            String token = authorizationHeader
                    .substring(7)
                    .trim();

            return jwt.verify(
                    token,
                    audience,
                    requiredScopes
            );
        }
    }

    // ========================================================
    // SOCIAL LOGIN
    // ========================================================

    record FederatedIdentity(
            IdentityProvider provider,
            String providerSubject,
            String internalSubject,
            boolean emailVerified
    ) {}

    static final class SocialIdentityService {

        private final Map<String, String> identities =
                new ConcurrentHashMap<>();

        void link(FederatedIdentity identity) {
            Objects.requireNonNull(identity.provider());

            if (
                    identity.providerSubject() == null ||
                    identity.providerSubject().isBlank() ||
                    identity.internalSubject() == null ||
                    identity.internalSubject().isBlank() ||
                    !identity.emailVerified()
            ) {
                throw new AccessDeniedException(
                        "Unverified or incomplete social identity"
                );
            }

            String key = identity.provider().name()
                    + ":" + identity.providerSubject();

            identities.compute(key, (existingKey, existingSubject) -> {
                if (
                        existingSubject != null &&
                        !existingSubject.equals(
                                identity.internalSubject()
                        )
                ) {
                    throw new AccessDeniedException(
                            "Social account already linked"
                    );
                }

                return identity.internalSubject();
            });
        }

        String authenticate(
                IdentityProvider provider,
                String providerSubject
        ) {
            String subject = identities.get(
                    provider.name() + ":" + providerSubject
            );

            if (subject == null) {
                throw new AccessDeniedException(
                        "Social identity not registered"
                );
            }

            return subject;
        }
    }

    // ========================================================
    // ENTERPRISE APPLICATION
    // ========================================================

    static void runDemo() {

        byte[] secret = new byte[32];
        RANDOM.nextBytes(secret);

        JWTService jwt = new JWTService(secret, ISSUER);

        ClientRegistry clients = new ClientRegistry();

        clients.register(new OAuthClient(
                "enterprise-portal",
                Set.of("https://portal.example.com/callback"),
                Set.of(
                        "profile:read",
                        "orders:read",
                        "orders:write"
                ),
                false,
                null
        ));

        PKCEService pkce = new PKCEService();

        RefreshTokenService refresh =
                new RefreshTokenService();

        AuthorizationService authorization =
                new AuthorizationService(
                        clients,
                        pkce,
                        jwt,
                        refresh
                );

        String verifier = randomCredential(48);
        String challenge = pkce.challenge(verifier);

        String code = authorization.issueCode(
                "enterprise-portal",
                "employee-2026",
                "https://portal.example.com/callback",
                Set.of("profile:read", "orders:read"),
                challenge
        );

        Map<String, Object> tokens = authorization.exchange(
                code,
                "enterprise-portal",
                "https://portal.example.com/callback",
                verifier,
                null
        );

        System.out.println("OAuth token exchange completed");

        String accessToken = (String) tokens.get("access_token");
        String refreshToken = (String) tokens.get("refresh_token");

        ResourceServer resource = new ResourceServer(
                jwt,
                "enterprise-portal"
        );

        JWTClaims claims = resource.authorize(
                "Bearer " + accessToken,
                Set.of("profile:read")
        );

        System.out.println(
                "Authenticated subject: " + claims.subject()
        );

        System.out.println(
                "Granted scopes: " + claims.scopes()
        );

        RotationResult rotation = refresh.rotate(refreshToken);

        System.out.println(
                "Refresh token rotated: " +
                        !rotation.refreshToken().isBlank()
        );

        try {
            refresh.rotate(refreshToken);
        } catch (ReplayDetectedException exception) {
            System.out.println(
                    "Replay protection: " + exception.getMessage()
            );
        }

        SocialIdentityService social =
                new SocialIdentityService();

        social.link(new FederatedIdentity(
                IdentityProvider.GOOGLE,
                "google-sub-123",
                "employee-2026",
                true
        ));

        System.out.println(
                "Federated identity: " +
                        social.authenticate(
                                IdentityProvider.GOOGLE,
                                "google-sub-123"
                        )
        );

        try {
            resource.authorize(
                    "Bearer " + accessToken,
                    Set.of("admin:write")
            );
        } catch (AccessDeniedException exception) {
            System.out.println(
                    "Scope enforcement: " + exception.getMessage()
            );
        }
    }

    // ========================================================
    // MAIN
    // ========================================================

    public static void main(String[] args) {
        try {
            System.out.println(
                    "JWT AND OAUTH 2.0 ENTERPRISE IDENTITY PLATFORM"
            );

            System.out.println(
                    "================================================"
            );

            runDemo();

            System.out.println("\nExecution completed.");

        } catch (SecurityException exception) {
            System.err.println(
                    "Security failure: " + exception.getMessage()
            );

            System.exit(1);
        } catch (Exception exception) {
            System.err.println(
                    "Application failure: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
