#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <deque>
#include <iomanip>
#include <iostream>
#include <map>
#include <memory>
#include <optional>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Advanced API Security and Governance Engine
 * Standard: C++17
 *
 * Models:
 * - API consumers and credentials
 * - Secret rotation and revocation
 * - Authentication decisions
 * - Scope-based authorization
 * - Sliding-window rate limiting
 * - Request validation
 * - Replay prevention
 * - Abuse detection
 * - IP restrictions
 * - API security policies
 * - Request evaluation and audit records
 *
 * Cryptographic HMAC verification in production should use
 * a maintained cryptographic library. This program models
 * the policy engine without implementing cryptography itself.
 */

using Clock = std::chrono::steady_clock;
using TimePoint = Clock::time_point;

// ---------------------------------------------------------
// Domain types
// ---------------------------------------------------------

enum class Decision {
    Allowed,
    Unauthorized,
    Forbidden,
    RateLimited,
    InvalidInput,
    ReplayDetected,
    AbuseBlocked,
    CapacityExceeded
};

enum class CredentialState {
    Active,
    Revoked
};

enum class Environment {
    Development,
    Staging,
    Production
};

struct APIClient {
    std::string id;
    std::string secretFingerprint;
    std::set<std::string> scopes;
    CredentialState state = CredentialState::Active;
    unsigned int secretVersion = 1;
};

struct APIRequest {
    std::string clientId;
    std::string ipAddress;
    std::string method;
    std::string path;
    std::string nonce;
    std::string signature;
    std::string secretFingerprint;
    std::string idempotencyKey;
    std::string body;
    double amount = 0.0;
    std::string email;
    TimePoint timestamp;
};

struct SecurityPolicy {
    std::size_t requestsPerWindow = 10;
    std::size_t burstLimit = 5;
    std::size_t failureThreshold = 5;
    std::size_t maxBodySize = 16384;
    std::chrono::seconds window{60};
    std::chrono::seconds timestampTolerance{300};
    std::chrono::seconds blockDuration{300};
    std::size_t maxConcurrentRequests = 100;
    bool requireSignature = true;
    bool requireIdempotency = true;
};

struct EvaluationResult {
    Decision decision;
    std::string reason;
    std::size_t remainingRequests = 0;
};

struct AuditRecord {
    std::string clientId;
    Decision decision;
    std::string reason;
    TimePoint timestamp;
};

// ---------------------------------------------------------
// Utility functions
// ---------------------------------------------------------

std::string decisionName(Decision decision) {
    switch (decision) {
        case Decision::Allowed: return "ALLOWED";
        case Decision::Unauthorized: return "UNAUTHORIZED";
        case Decision::Forbidden: return "FORBIDDEN";
        case Decision::RateLimited: return "RATE_LIMITED";
        case Decision::InvalidInput: return "INVALID_INPUT";
        case Decision::ReplayDetected: return "REPLAY_DETECTED";
        case Decision::AbuseBlocked: return "ABUSE_BLOCKED";
        case Decision::CapacityExceeded: return "CAPACITY_EXCEEDED";
    }

    return "UNKNOWN";
}

void validateClientId(const std::string& id) {
    static const std::regex pattern("[A-Za-z0-9_-]{3,64}");

    if (!std::regex_match(id, pattern)) {
        throw std::invalid_argument("Invalid client identifier");
    }
}

bool validEmail(const std::string& email) {
    static const std::regex pattern(
        R"(^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$)"
    );

    return std::regex_match(email, pattern);
}

// ---------------------------------------------------------
// Credential management
// ---------------------------------------------------------

class CredentialStore {
private:
    std::unordered_map<std::string, APIClient> clients;

public:
    void registerClient(const APIClient& client) {
        validateClientId(client.id);

        if (client.secretFingerprint.size() < 32) {
            throw std::invalid_argument(
                "Secret fingerprint must contain at least 32 characters"
            );
        }

        if (client.scopes.empty()) {
            throw std::invalid_argument("Client requires at least one scope");
        }

        if (clients.count(client.id)) {
            throw std::runtime_error("Duplicate API client");
        }

        clients.emplace(client.id, client);
    }

    const APIClient* find(const std::string& id) const {
        auto it = clients.find(id);

        if (it == clients.end()) {
            return nullptr;
        }

        return &it->second;
    }

    void rotate(
        const std::string& id,
        const std::string& newFingerprint
    ) {
        auto it = clients.find(id);

        if (it == clients.end()) {
            throw std::runtime_error("Unknown API client");
        }

        if (newFingerprint.size() < 32) {
            throw std::invalid_argument("Replacement secret is too short");
        }

        it->second.secretFingerprint = newFingerprint;
        ++it->second.secretVersion;
    }

    void revoke(const std::string& id) {
        auto it = clients.find(id);

        if (it == clients.end()) {
            throw std::runtime_error("Unknown API client");
        }

        it->second.state = CredentialState::Revoked;
    }
};

// ---------------------------------------------------------
// Sliding-window rate limiter
// ---------------------------------------------------------

class SlidingWindowLimiter {
private:
    std::size_t limit;
    std::chrono::seconds window;

    std::unordered_map<std::string, std::deque<TimePoint>> events;

public:
    SlidingWindowLimiter(
        std::size_t maximum,
        std::chrono::seconds duration
    ) : limit(maximum), window(duration) {
        if (limit == 0 || window.count() <= 0) {
            throw std::invalid_argument("Invalid rate-limit configuration");
        }
    }

    bool consume(const std::string& identity, TimePoint now) {
        auto& queue = events[identity];

        while (
            !queue.empty() &&
            queue.front() <= now - window
        ) {
            queue.pop_front();
        }

        if (queue.size() >= limit) {
            return false;
        }

        queue.push_back(now);
        return true;
    }

    std::size_t remaining(
        const std::string& identity,
        TimePoint now
    ) {
        auto& queue = events[identity];

        while (
            !queue.empty() &&
            queue.front() <= now - window
        ) {
            queue.pop_front();
        }

        return limit > queue.size() ? limit - queue.size() : 0;
    }

    void cleanup(TimePoint now) {
        for (auto it = events.begin(); it != events.end();) {
            auto& queue = it->second;

            while (
                !queue.empty() &&
                queue.front() <= now - window
            ) {
                queue.pop_front();
            }

            if (queue.empty()) {
                it = events.erase(it);
            } else {
                ++it;
            }
        }
    }
};

// ---------------------------------------------------------
// Replay protection
// ---------------------------------------------------------

class ReplayGuard {
private:
    std::unordered_map<std::string, TimePoint> nonces;

public:
    bool accept(
        const std::string& client,
        const std::string& nonce,
        TimePoint expiry,
        TimePoint now
    ) {
        for (auto it = nonces.begin(); it != nonces.end();) {
            if (it->second <= now) {
                it = nonces.erase(it);
            } else {
                ++it;
            }
        }

        std::string key = client + ":" + nonce;

        if (nonces.count(key)) {
            return false;
        }

        nonces.emplace(key, expiry);
        return true;
    }
};

// ---------------------------------------------------------
// Abuse detection
// ---------------------------------------------------------

class AbuseDetector {
private:
    std::unordered_map<std::string, std::size_t> failures;
    std::unordered_map<std::string, TimePoint> blocked;

    std::size_t threshold;
    std::chrono::seconds duration;

public:
    AbuseDetector(
        std::size_t thresholdValue,
        std::chrono::seconds blockDuration
    ) : threshold(thresholdValue), duration(blockDuration) {
        if (threshold == 0 || duration.count() <= 0) {
            throw std::invalid_argument("Invalid abuse policy");
        }
    }

    bool isBlocked(const std::string& identity, TimePoint now) {
        auto it = blocked.find(identity);

        if (it == blocked.end()) {
            return false;
        }

        if (it->second <= now) {
            blocked.erase(it);
            return false;
        }

        return true;
    }

    void failure(const std::string& identity, TimePoint now) {
        auto& count = failures[identity];
        ++count;

        if (count >= threshold) {
            blocked[identity] = now + duration;
            failures.erase(identity);
        }
    }

    void success(const std::string& identity) {
        failures.erase(identity);
    }
};

// ---------------------------------------------------------
// Input validation
// ---------------------------------------------------------

class RequestValidator {
public:
    static void validate(
        const APIRequest& request,
        const SecurityPolicy& policy
    ) {
        if (request.body.size() > policy.maxBodySize) {
            throw std::invalid_argument("Request body too large");
        }

        if (request.method != "POST") {
            throw std::invalid_argument("HTTP method not permitted");
        }

        if (request.path != "/api/v1/payments") {
            throw std::invalid_argument("Unknown endpoint");
        }

        if (
            request.amount <= 0 ||
            request.amount > 1000000 ||
            !std::isfinite(request.amount)
        ) {
            throw std::invalid_argument("Invalid payment amount");
        }

        if (!validEmail(request.email)) {
            throw std::invalid_argument("Invalid email address");
        }

        if (request.nonce.size() < 16 || request.nonce.size() > 64) {
            throw std::invalid_argument("Invalid nonce length");
        }

        if (
            policy.requireIdempotency &&
            request.idempotencyKey.size() < 16
        ) {
            throw std::invalid_argument("Idempotency key required");
        }
    }
};

// ---------------------------------------------------------
// API security engine
// ---------------------------------------------------------

class APISecurityEngine {
private:
    SecurityPolicy policy;
    CredentialStore credentials;
    SlidingWindowLimiter clientLimiter;
    SlidingWindowLimiter ipLimiter;
    ReplayGuard replayGuard;
    AbuseDetector abuseDetector;

    std::vector<AuditRecord> audit;
    std::set<std::string> completedOperations;
    std::size_t activeRequests = 0;

    EvaluationResult reject(
        const APIRequest& request,
        Decision decision,
        const std::string& reason,
        TimePoint now
    ) {
        audit.push_back({
            request.clientId,
            decision,
            reason,
            now
        });

        return {
            decision,
            reason,
            clientLimiter.remaining(request.clientId, now)
        };
    }

public:
    explicit APISecurityEngine(SecurityPolicy configuration)
        : policy(configuration),
          clientLimiter(
              configuration.requestsPerWindow,
              configuration.window
          ),
          ipLimiter(
              configuration.requestsPerWindow * 2,
              configuration.window
          ),
          abuseDetector(
              configuration.failureThreshold,
              configuration.blockDuration
          ) {}

    CredentialStore& credentialStore() {
        return credentials;
    }

    EvaluationResult evaluate(
        const APIRequest& request,
        TimePoint now
    ) {
        if (
            abuseDetector.isBlocked(request.clientId, now) ||
            abuseDetector.isBlocked(request.ipAddress, now)
        ) {
            return reject(
                request,
                Decision::AbuseBlocked,
                "Identity or IP address blocked",
                now
            );
        }

        if (!clientLimiter.consume(request.clientId, now)) {
            return reject(
                request,
                Decision::RateLimited,
                "Client request limit exceeded",
                now
            );
        }

        if (!ipLimiter.consume(request.ipAddress, now)) {
            return reject(
                request,
                Decision::RateLimited,
                "IP request limit exceeded",
                now
            );
        }

        if (activeRequests >= policy.maxConcurrentRequests) {
            return reject(
                request,
                Decision::CapacityExceeded,
                "Maximum concurrent request count reached",
                now
            );
        }

        ++activeRequests;

        try {
            const APIClient* client = credentials.find(request.clientId);

            if (
                client == nullptr ||
                client->state != CredentialState::Active
            ) {
                abuseDetector.failure(request.clientId, now);

                --activeRequests;

                return reject(
                    request,
                    Decision::Unauthorized,
                    "Invalid or revoked credential",
                    now
                );
            }

            if (
                std::chrono::duration_cast<std::chrono::seconds>(
                    now - request.timestamp
                ).count() > policy.timestampTolerance.count() ||
                request.timestamp > now + policy.timestampTolerance
            ) {
                abuseDetector.failure(request.clientId, now);

                --activeRequests;

                return reject(
                    request,
                    Decision::Unauthorized,
                    "Expired request timestamp",
                    now
                );
            }

            if (
                policy.requireSignature &&
                (
                    request.signature.size() != 64 ||
                    request.secretFingerprint != client->secretFingerprint
                )
            ) {
                abuseDetector.failure(request.clientId, now);

                --activeRequests;

                return reject(
                    request,
                    Decision::Unauthorized,
                    "Signature verification failed",
                    now
                );
            }

            if (!client->scopes.count("payments:create")) {
                --activeRequests;

                return reject(
                    request,
                    Decision::Forbidden,
                    "Required scope is missing",
                    now
                );
            }

            if (!replayGuard.accept(
                request.clientId,
                request.nonce,
                now + policy.timestampTolerance,
                now
            )) {
                abuseDetector.failure(request.clientId, now);

                --activeRequests;

                return reject(
                    request,
                    Decision::ReplayDetected,
                    "Duplicate request nonce",
                    now
                );
            }

            RequestValidator::validate(request, policy);

            if (
                policy.requireIdempotency &&
                completedOperations.count(
                    request.clientId + ":" + request.idempotencyKey
                )
            ) {
                --activeRequests;

                return reject(
                    request,
                    Decision::Allowed,
                    "Previously completed operation",
                    now
                );
            }

            if (policy.requireIdempotency) {
                completedOperations.insert(
                    request.clientId + ":" + request.idempotencyKey
                );
            }

            abuseDetector.success(request.clientId);

            --activeRequests;

            audit.push_back({
                request.clientId,
                Decision::Allowed,
                "Request accepted",
                now
            });

            return {
                Decision::Allowed,
                "Request accepted",
                clientLimiter.remaining(request.clientId, now)
            };

        } catch (const std::invalid_argument& error) {
            --activeRequests;

            return reject(
                request,
                Decision::InvalidInput,
                error.what(),
                now
            );
        }
    }

    void printAudit() const {
        std::cout << "\nSecurity audit records\n";

        for (const auto& record : audit) {
            std::cout
                << record.clientId << " | "
                << decisionName(record.decision) << " | "
                << record.reason << '\n';
        }
    }
};

// ---------------------------------------------------------
// Demonstration
// ---------------------------------------------------------

int main() {
    try {
        SecurityPolicy policy;

        policy.requestsPerWindow = 3;
        policy.failureThreshold = 3;
        policy.requireSignature = true;
        policy.requireIdempotency = true;

        APISecurityEngine engine(policy);

        APIClient client{
            "enterprise-client",
            std::string(64, 'A'),
            {"payments:create", "payments:read"},
            CredentialState::Active,
            1
        };

        engine.credentialStore().registerClient(client);

        const auto now = Clock::now();

        APIRequest request{
            "enterprise-client",
            "192.0.2.10",
            "POST",
            "/api/v1/payments",
            "1234567890123456",
            std::string(64, 'B'),
            std::string(64, 'A'),
            "payment-operation-0001",
            R"({"name":"Customer","amount":2500})",
            2500.0,
            "customer@example.com",
            now
        };

        for (int i = 0; i < 4; ++i) {
            request.nonce = "nonce-value-" + std::to_string(i);

            auto result = engine.evaluate(
                request,
                now + std::chrono::seconds(i)
            );

            std::cout
                << "Request " << i + 1 << ": "
                << decisionName(result.decision)
                << " | " << result.reason
                << " | Remaining: " << result.remainingRequests
                << '\n';
        }

        engine.printAudit();

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }
}
