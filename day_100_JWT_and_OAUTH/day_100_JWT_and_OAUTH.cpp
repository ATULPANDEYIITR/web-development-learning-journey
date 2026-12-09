#include <algorithm>
#include <chrono>
#include <cstdint>
#include <functional>
#include <iostream>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

/*
 * JWT AND OAUTH 2.0 REPOSITORY-INDEPENDENT SECURITY ENGINE
 *
 * C++17 standard-library implementation.
 *
 * Focus:
 * - OAuth clients and registered redirect URIs
 * - Authorization-code lifecycle
 * - PKCE verification interface
 * - Access-token claims
 * - Token expiration and audience enforcement
 * - Scope-based authorization
 * - Refresh-token rotation
 * - Token-family replay detection
 * - Social identity federation
 * - Security audit events
 *
 * Cryptographic boundary:
 * C++17 has no standard JWT, SHA-256, or HMAC implementation.
 * This program uses opaque credentials and an injected signature
 * verifier interface. Its demonstration verifier is NOT cryptographic.
 * A production verifier must use a vetted cryptographic library.
 */

namespace security {

// ============================================================
// EXCEPTIONS
// ============================================================

class SecurityException : public std::runtime_error {
public:
    explicit SecurityException(const std::string& message)
        : std::runtime_error(message) {}
};

class InvalidGrant : public SecurityException {
public:
    using SecurityException::SecurityException;
};

class InvalidToken : public SecurityException {
public:
    using SecurityException::SecurityException;
};

class AccessDenied : public SecurityException {
public:
    using SecurityException::SecurityException;
};

class ReplayDetected : public SecurityException {
public:
    using SecurityException::SecurityException;
};

// ============================================================
// TIME
// ============================================================

using Clock = std::chrono::system_clock;
using Timestamp = std::chrono::system_clock::time_point;

Timestamp currentTime() {
    return Clock::now();
}

std::int64_t unixTime(Timestamp value) {
    return std::chrono::duration_cast<std::chrono::seconds>(
        value.time_since_epoch()
    ).count();
}

// ============================================================
// ENUMERATIONS
// ============================================================

enum class TokenState {
    ACTIVE,
    REVOKED,
    EXPIRED
};

enum class CodeState {
    ISSUED,
    CONSUMED,
    EXPIRED
};

enum class Provider {
    GOOGLE,
    GITHUB,
    MICROSOFT
};

// ============================================================
// IDENTIFIER GENERATOR
// ============================================================

class CredentialGenerator {
private:
    std::random_device device_;

public:
    std::string generate() {
        std::ostringstream output;

        for (int i = 0; i < 8; ++i) {
            const std::uint32_t value =
                (static_cast<std::uint32_t>(device_()) << 16)
                ^ static_cast<std::uint32_t>(device_());

            output << std::hex << value;
        }

        return output.str();
    }
};

// ============================================================
// DOMAIN STRUCTURES
// ============================================================

struct JWTClaims {
    std::string issuer;
    std::string subject;
    std::string audience;
    std::string tokenId;

    std::int64_t issuedAt = 0;
    std::int64_t notBefore = 0;
    std::int64_t expiresAt = 0;

    std::set<std::string> scopes;
};

struct OAuthClient {
    std::string clientId;
    std::set<std::string> redirectUris;
    std::set<std::string> allowedScopes;
    bool confidential = false;
};

struct AuthorizationCode {
    std::string code;
    std::string clientId;
    std::string subject;
    std::string redirectUri;
    std::string pkceChallenge;

    std::set<std::string> scopes;

    Timestamp expiresAt;
    CodeState state = CodeState::ISSUED;
};

struct RefreshToken {
    std::string credential;
    std::string familyId;
    std::string subject;

    std::set<std::string> scopes;

    Timestamp expiresAt;
    TokenState state = TokenState::ACTIVE;
};

struct SecurityEvent {
    std::string eventType;
    std::string subject;
    Timestamp timestamp;
};

// ============================================================
// CRYPTOGRAPHIC VERIFICATION INTERFACE
// ============================================================

class SignatureVerifier {
public:
    virtual ~SignatureVerifier() = default;

    virtual bool verify(
        const std::string& encodedHeader,
        const std::string& encodedPayload,
        const std::string& signature
    ) const = 0;
};

// Demonstration-only verifier.
// It does not provide cryptographic security.
class DemonstrationVerifier final : public SignatureVerifier {
public:
    bool verify(
        const std::string& header,
        const std::string& payload,
        const std::string& signature
    ) const override {
        return !header.empty()
            && !payload.empty()
            && signature == "DEMO_VALID_SIGNATURE";
    }
};

// ============================================================
// JWT CLAIM VALIDATION
// ============================================================

class JWTValidator {
private:
    std::string issuer_;
    const SignatureVerifier& verifier_;

public:
    JWTValidator(
        std::string issuer,
        const SignatureVerifier& verifier
    )
        : issuer_(std::move(issuer)),
          verifier_(verifier) {}

    JWTClaims validate(
        const JWTClaims& claims,
        const std::string& audience,
        const std::set<std::string>& requiredScopes
    ) const {

        if (claims.issuer != issuer_) {
            throw InvalidToken("Issuer mismatch");
        }

        if (claims.audience != audience) {
            throw InvalidToken("Audience mismatch");
        }

        if (
            claims.subject.empty()
            || claims.tokenId.empty()
        ) {
            throw InvalidToken("Missing subject or token identifier");
        }

        const auto now = unixTime(currentTime());

        constexpr std::int64_t skew = 30;

        if (claims.issuedAt > now + skew) {
            throw InvalidToken("Token issued in future");
        }

        if (claims.notBefore > now + skew) {
            throw InvalidToken("Token is not yet valid");
        }

        if (claims.expiresAt <= now - skew) {
            throw InvalidToken("Token expired");
        }

        if (
            claims.expiresAt <= claims.issuedAt
            || claims.notBefore > claims.expiresAt
        ) {
            throw InvalidToken("Invalid token lifetime");
        }

        for (const auto& scope : requiredScopes) {
            if (claims.scopes.find(scope) == claims.scopes.end()) {
                throw AccessDenied("Missing scope: " + scope);
            }
        }

        return claims;
    }

    bool verifySignature(
        const std::string& header,
        const std::string& payload,
        const std::string& signature
    ) const {
        return verifier_.verify(header, payload, signature);
    }
};

// ============================================================
// PKCE S256 INTERFACE
// ============================================================

class PKCEVerifier {
public:
    virtual ~PKCEVerifier() = default;

    virtual bool verify(
        const std::string& verifier,
        const std::string& challenge
    ) const = 0;
};

// Demonstration implementation.
// Production systems must use SHA-256 and Base64URL encoding.
class DemonstrationPKCEVerifier final : public PKCEVerifier {
public:
    bool verify(
        const std::string& verifier,
        const std::string& challenge
    ) const override {
        return verifier.size() >= 43
            && verifier.size() <= 128
            && challenge == "DEMO_PKCE_CHALLENGE";
    }
};

// ============================================================
// AUDIT SERVICE
// ============================================================

class AuditService {
private:
    std::vector<SecurityEvent> events_;

public:
    void record(
        const std::string& type,
        const std::string& subject
    ) {
        events_.push_back({
            type,
            subject,
            currentTime()
        });
    }

    const std::vector<SecurityEvent>& events() const {
        return events_;
    }

    std::size_t count(const std::string& type) const {
        return static_cast<std::size_t>(
            std::count_if(
                events_.begin(),
                events_.end(),
                [&](const SecurityEvent& event) {
                    return event.eventType == type;
                }
            )
        );
    }
};

// ============================================================
// OAUTH CLIENT REGISTRY
// ============================================================

class ClientRegistry {
private:
    std::unordered_map<std::string, OAuthClient> clients_;

public:
    void registerClient(const OAuthClient& client) {

        if (client.clientId.empty()) {
            throw std::invalid_argument("Client ID is required");
        }

        if (client.redirectUris.empty()) {
            throw std::invalid_argument("Redirect URI required");
        }

        if (clients_.count(client.clientId)) {
            throw std::invalid_argument("Duplicate client ID");
        }

        clients_.emplace(client.clientId, client);
    }

    const OAuthClient& get(const std::string& id) const {
        auto it = clients_.find(id);

        if (it == clients_.end()) {
            throw InvalidGrant("Unknown OAuth client");
        }

        return it->second;
    }

    void validateAuthorization(
        const std::string& clientId,
        const std::string& redirectUri,
        const std::set<std::string>& requestedScopes
    ) const {

        const auto& client = get(clientId);

        if (!client.redirectUris.count(redirectUri)) {
            throw AccessDenied("Unregistered redirect URI");
        }

        for (const auto& scope : requestedScopes) {
            if (!client.allowedScopes.count(scope)) {
                throw AccessDenied("Unauthorized scope: " + scope);
            }
        }
    }
};

// ============================================================
// REFRESH TOKEN ENGINE
// ============================================================

class RefreshTokenEngine {
private:
    CredentialGenerator generator_;

    std::unordered_map<std::string, RefreshToken> tokens_;

    std::unordered_map<
        std::string,
        std::unordered_set<std::string>
    > families_;

    AuditService& audit_;

    void revokeFamily(const std::string& familyId) {
        auto family = families_.find(familyId);

        if (family == families_.end()) return;

        for (const auto& credential : family->second) {
            tokens_.at(credential).state = TokenState::REVOKED;
        }

        audit_.record("REFRESH_FAMILY_REVOKED", familyId);
    }

public:
    explicit RefreshTokenEngine(AuditService& audit)
        : audit_(audit) {}

    std::string issue(
        const std::string& subject,
        const std::set<std::string>& scopes,
        const std::string& familyId = ""
    ) {

        if (subject.empty()) {
            throw std::invalid_argument("Subject is required");
        }

        const std::string family =
            familyId.empty() ? generator_.generate() : familyId;

        const std::string credential = generator_.generate();

        RefreshToken record{
            credential,
            family,
            subject,
            scopes,
            currentTime() + std::chrono::hours(24 * 7),
            TokenState::ACTIVE
        };

        tokens_.emplace(credential, record);
        families_[family].insert(credential);

        return credential;
    }

    std::string rotate(const std::string& oldCredential) {

        auto it = tokens_.find(oldCredential);

        if (it == tokens_.end()) {
            throw InvalidGrant("Unknown refresh token");
        }

        auto& old = it->second;

        if (old.state != TokenState::ACTIVE) {
            revokeFamily(old.familyId);
            audit_.record("REFRESH_REPLAY", old.subject);

            throw ReplayDetected("Refresh token replay detected");
        }

        if (old.expiresAt <= currentTime()) {
            old.state = TokenState::EXPIRED;
            throw InvalidGrant("Refresh token expired");
        }

        const std::string subject = old.subject;
        const auto scopes = old.scopes;
        const std::string family = old.familyId;

        // Copy required fields before insertion to avoid relying
        // on references after unordered_map rehashing.
        old.state = TokenState::REVOKED;

        return issue(subject, scopes, family);
    }

    void revoke(const std::string& credential) {
        auto it = tokens_.find(credential);

        if (it != tokens_.end()) {
            revokeFamily(it->second.familyId);
        }
    }

    std::size_t activeCount() const {
        return static_cast<std::size_t>(
            std::count_if(
                tokens_.begin(),
                tokens_.end(),
                [](const auto& item) {
                    return item.second.state == TokenState::ACTIVE;
                }
            )
        );
    }
};

// ============================================================
// OAUTH AUTHORIZATION SERVER
// ============================================================

class OAuthAuthorizationServer {
private:
    ClientRegistry& clients_;
    const PKCEVerifier& pkce_;
    CredentialGenerator generator_;
    AuditService& audit_;

    std::unordered_map<std::string, AuthorizationCode> codes_;

public:
    OAuthAuthorizationServer(
        ClientRegistry& clients,
        const PKCEVerifier& pkce,
        AuditService& audit
    )
        : clients_(clients),
          pkce_(pkce),
          audit_(audit) {}

    std::string issueCode(
        const std::string& clientId,
        const std::string& subject,
        const std::string& redirectUri,
        const std::set<std::string>& scopes,
        const std::string& challenge
    ) {

        clients_.validateAuthorization(
            clientId,
            redirectUri,
            scopes
        );

        if (subject.empty() || challenge.empty()) {
            throw std::invalid_argument(
                "Authenticated subject and PKCE challenge required"
            );
        }

        const std::string code = generator_.generate();

        codes_.emplace(
            code,
            AuthorizationCode{
                code,
                clientId,
                subject,
                redirectUri,
                challenge,
                scopes,
                currentTime() + std::chrono::minutes(5),
                CodeState::ISSUED
            }
        );

        audit_.record("AUTHORIZATION_CODE_ISSUED", subject);

        return code;
    }

    AuthorizationCode consumeCode(
        const std::string& code,
        const std::string& clientId,
        const std::string& redirectUri,
        const std::string& verifier
    ) {

        auto it = codes_.find(code);

        if (it == codes_.end()) {
            throw InvalidGrant("Unknown authorization code");
        }

        auto& record = it->second;

        if (record.state != CodeState::ISSUED) {
            throw InvalidGrant("Authorization code already consumed");
        }

        if (record.expiresAt <= currentTime()) {
            record.state = CodeState::EXPIRED;
            throw InvalidGrant("Authorization code expired");
        }

        if (
            record.clientId != clientId
            || record.redirectUri != redirectUri
        ) {
            throw InvalidGrant("Client or redirect mismatch");
        }

        if (!pkce_.verify(verifier, record.pkceChallenge)) {
            throw InvalidGrant("PKCE validation failed");
        }

        record.state = CodeState::CONSUMED;

        audit_.record("AUTHORIZATION_CODE_CONSUMED", record.subject);

        return record;
    }
};

// ============================================================
// RESOURCE SERVER
// ============================================================

class ResourceServer {
private:
    const JWTValidator& validator_;
    std::string audience_;

public:
    ResourceServer(
        const JWTValidator& validator,
        std::string audience
    )
        : validator_(validator),
          audience_(std::move(audience)) {}

    JWTClaims authorize(
        const JWTClaims& claims,
        const std::set<std::string>& requiredScopes
    ) const {
        return validator_.validate(
            claims,
            audience_,
            requiredScopes
        );
    }
};

// ============================================================
// SOCIAL IDENTITY FEDERATION
// ============================================================

class SocialIdentityRegistry {
private:
    std::map<std::pair<Provider, std::string>, std::string> identities_;

public:
    void link(
        Provider provider,
        const std::string& providerSubject,
        const std::string& internalSubject,
        bool emailVerified
    ) {
        if (
            providerSubject.empty()
            || internalSubject.empty()
            || !emailVerified
        ) {
            throw AccessDenied("Invalid federated identity");
        }

        const auto key = std::make_pair(provider, providerSubject);

        auto it = identities_.find(key);

        if (
            it != identities_.end()
            && it->second != internalSubject
        ) {
            throw AccessDenied("Social identity already linked");
        }

        identities_[key] = internalSubject;
    }

    std::string authenticate(
        Provider provider,
        const std::string& providerSubject
    ) const {
        auto it = identities_.find(
            std::make_pair(provider, providerSubject)
        );

        if (it == identities_.end()) {
            throw AccessDenied("Unknown federated identity");
        }

        return it->second;
    }
};

// ============================================================
// APPLICATION
// ============================================================

void runDemonstration() {

    std::cout << "JWT AND OAUTH 2.0 SECURITY ENGINE\n";
    std::cout << "=================================\n\n";

    AuditService audit;

    ClientRegistry clients;

    OAuthClient client{
        "enterprise-web",
        {"https://portal.example.com/callback"},
        {"profile:read", "orders:read", "orders:write"},
        false
    };

    clients.registerClient(client);

    DemonstrationPKCEVerifier pkce;

    OAuthAuthorizationServer authorizationServer(
        clients,
        pkce,
        audit
    );

    const std::string code = authorizationServer.issueCode(
        "enterprise-web",
        "employee-2026",
        "https://portal.example.com/callback",
        {"profile:read", "orders:read"},
        "DEMO_PKCE_CHALLENGE"
    );

    const AuthorizationCode authorized =
        authorizationServer.consumeCode(
            code,
            "enterprise-web",
            "https://portal.example.com/callback",
            std::string(43, 'v')
        );

    std::cout << "Authorization code consumed: "
              << (authorized.state == CodeState::CONSUMED)
              << "\n";

    RefreshTokenEngine refresh(audit);

    const std::string initialRefresh = refresh.issue(
        authorized.subject,
        authorized.scopes
    );

    const std::string rotatedRefresh = refresh.rotate(initialRefresh);

    std::cout << "Refresh token rotated: "
              << !rotatedRefresh.empty()
              << "\n";

    try {
        refresh.rotate(initialRefresh);
    } catch (const ReplayDetected& error) {
        std::cout << "Replay protection: "
                  << error.what()
                  << "\n";
    }

    DemonstrationVerifier signatureVerifier;

    JWTValidator validator(
        "https://identity.example.com",
        signatureVerifier
    );

    const auto now = unixTime(currentTime());

    JWTClaims claims{
        "https://identity.example.com",
        "employee-2026",
        "enterprise-web",
        "token-001",
        now,
        now,
        now + 900,
        {"profile:read", "orders:read"}
    };

    ResourceServer resource(
        validator,
        "enterprise-web"
    );

    auto result = resource.authorize(
        claims,
        {"profile:read"}
    );

    std::cout << "Authenticated subject: "
              << result.subject
              << "\n";

    try {
        resource.authorize(
            claims,
            {"admin:write"}
        );
    } catch (const AccessDenied& error) {
        std::cout << "Scope enforcement: "
                  << error.what()
                  << "\n";
    }

    SocialIdentityRegistry social;

    social.link(
        Provider::GOOGLE,
        "google-sub-123",
        "employee-2026",
        true
    );

    std::cout << "Social login subject: "
              << social.authenticate(
                  Provider::GOOGLE,
                  "google-sub-123"
              )
              << "\n";

    std::cout << "Active refresh tokens: "
              << refresh.activeCount()
              << "\n";

    std::cout << "Replay events recorded: "
              << audit.count("REFRESH_REPLAY")
              << "\n";
}

// ============================================================
// ENTRY POINT
// ============================================================

int main() {
    try {
        runDemonstration();
        return 0;
    } catch (const std::exception& error) {
        std::cerr << "Security engine failure: "
                  << error.what()
                  << "\n";

        return 1;
    }
}
