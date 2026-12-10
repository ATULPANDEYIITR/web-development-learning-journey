#include <algorithm>
#include <array>
#include <cctype>
#include <chrono>
#include <cstdint>
#include <exception>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * Web Security Policy Engine
 * C++17
 *
 * Models request security decisions for:
 * XSS, CSRF, SQL injection, CORS, clickjacking,
 * and HTTP security headers.
 *
 * This program evaluates security policies. It is not
 * a replacement for a production HTTP server or WAF.
 */

enum class AttackType {
    XSS,
    CSRF,
    SQLInjection,
    CORS,
    Clickjacking,
    SecurityHeaders
};

enum class Decision {
    ALLOW,
    BLOCK,
    REQUIRE_VALIDATION
};

enum class HTTPMethod {
    GET,
    HEAD,
    OPTIONS,
    POST,
    PUT,
    PATCH,
    DELETE
};

struct SecurityResult {
    Decision decision;
    AttackType attack;
    std::string reason;
};

struct Request {
    std::string origin;
    std::string method;
    std::string contentType;
    std::string sessionId;
    std::string csrfToken;
    std::string userInput;
    bool authenticated = false;
    bool cookieBasedAuthentication = false;
    bool framed = false;
};

struct SecurityPolicy {
    std::set<std::string> allowedOrigins{
        "https://app.example.com",
        "https://admin.example.com"
    };

    std::set<std::string> allowedMethods{
        "GET", "HEAD", "OPTIONS", "POST", "PUT", "PATCH", "DELETE"
    };

    bool requireCSRF = true;
    bool blockFraming = true;
    bool parameterizedQueriesOnly = true;
    bool requireCSP = true;
    bool requireHTTPS = true;
};

struct SecurityEvent {
    AttackType type;
    Decision decision;
    std::string message;
};

class SecurityException : public std::runtime_error {
public:
    explicit SecurityException(const std::string& message)
        : std::runtime_error(message) {}
};

// ============================================================
// Input Validation
// ============================================================

class Validator {
public:

    static bool validIdentifier(const std::string& value) {
        if (value.empty() || value.size() > 18) {
            return false;
        }

        if (value.front() == '0') {
            return false;
        }

        return std::all_of(
            value.begin(),
            value.end(),
            [](unsigned char c) {
                return std::isdigit(c);
            }
        );
    }

    static bool validText(
        const std::string& value,
        std::size_t maximum = 2000
    ) {
        return value.size() <= maximum &&
            value.find('\0') == std::string::npos;
    }

    static bool validHTTPSOrigin(const std::string& origin) {
        constexpr const char* prefix = "https://";

        if (origin.rfind(prefix, 0) != 0) {
            return false;
        }

        if (origin.size() > 2048) {
            return false;
        }

        if (
            origin.find('@') != std::string::npos ||
            origin.find('/') != 8 ||
            origin.find('?') != std::string::npos ||
            origin.find('#') != std::string::npos
        ) {
            return false;
        }

        return true;
    }

    static std::string uppercase(std::string value) {
        std::transform(
            value.begin(),
            value.end(),
            value.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::toupper(c));
            }
        );

        return value;
    }
};

// ============================================================
// XSS Protection
// ============================================================

class XSSProtection {
public:

    static std::string escapeHTML(const std::string& input) {
        if (!Validator::validText(input)) {
            throw SecurityException("Invalid text input.");
        }

        std::string output;
        output.reserve(input.size() * 2);

        for (char c : input) {
            switch (c) {
                case '&': output += "&amp;"; break;
                case '<': output += "&lt;"; break;
                case '>': output += "&gt;"; break;
                case '"': output += "&quot;"; break;
                case '\'': output += "&#x27;"; break;
                default: output += c;
            }
        }

        return output;
    }

    static std::string renderComment(
        const std::string& username,
        const std::string& comment
    ) {
        return "<article><strong>" +
            escapeHTML(username) +
            "</strong><p>" +
            escapeHTML(comment) +
            "</p></article>";
    }
};

// ============================================================
// CSRF Protection
// ============================================================

struct Session {
    std::string id;
    std::string token;
    std::uint64_t createdAt;
    int userId;
};

class CSRFProtection {
private:

    std::unordered_map<std::string, Session> sessions;
    std::uint64_t timeoutSeconds = 1800;

public:

    static std::uint64_t currentTime() {
        return static_cast<std::uint64_t>(
            std::chrono::duration_cast<std::chrono::seconds>(
                std::chrono::system_clock::now().time_since_epoch()
            ).count()
        );
    }

    void registerSession(const Session& session) {
        if (session.id.empty() || session.token.empty()) {
            throw SecurityException("Invalid session.");
        }

        if (session.userId <= 0) {
            throw SecurityException("Invalid user.");
        }

        if (session.createdAt > currentTime()) {
            throw SecurityException("Future session timestamp.");
        }

        sessions.insert_or_assign(session.id, session);
    }

    bool verify(
        const std::string& sessionId,
        const std::string& token
    ) {
        auto iterator = sessions.find(sessionId);

        if (iterator == sessions.end()) {
            throw SecurityException("Unknown session.");
        }

        const Session& session = iterator->second;
        const auto now = currentTime();

        if (now < session.createdAt ||
            now - session.createdAt > timeoutSeconds) {
            sessions.erase(iterator);
            throw SecurityException("Expired session.");
        }

        // Constant-time comparison reduces timing leakage.
        if (session.token.size() != token.size()) {
            throw SecurityException("Invalid CSRF token.");
        }

        unsigned char difference = 0;

        for (std::size_t i = 0; i < token.size(); ++i) {
            difference |= static_cast<unsigned char>(
                session.token[i] ^ token[i]
            );
        }

        if (difference != 0) {
            throw SecurityException("CSRF verification failed.");
        }

        return true;
    }

    bool revoke(const std::string& sessionId) {
        return sessions.erase(sessionId) > 0;
    }
};

// ============================================================
// SQL Injection Prevention
// ============================================================

struct QueryParameter {
    std::string value;
};

class SafeQuery {
private:

    std::string statement;
    std::vector<QueryParameter> parameters;

public:

    explicit SafeQuery(std::string sql)
        : statement(std::move(sql)) {

        if (
            statement.find(';') != std::string::npos ||
            statement.find("--") != std::string::npos ||
            statement.find("/*") != std::string::npos
        ) {
            throw SecurityException(
                "Multiple statements or SQL comments are prohibited."
            );
        }
    }

    void bind(std::string value) {
        if (!Validator::validText(value, 2000)) {
            throw SecurityException("Invalid SQL parameter.");
        }

        parameters.push_back({std::move(value)});
    }

    const std::string& sql() const {
        return statement;
    }

    const std::vector<QueryParameter>& values() const {
        return parameters;
    }

    bool ready() const {
        return !statement.empty() && !parameters.empty();
    }
};

// ============================================================
// CORS Protection
// ============================================================

class CORSPolicy {
private:

    const SecurityPolicy& policy;

public:

    explicit CORSPolicy(const SecurityPolicy& value)
        : policy(value) {}

    SecurityResult evaluate(
        const std::string& origin,
        const std::string& method
    ) const {

        if (!Validator::validHTTPSOrigin(origin)) {
            return {
                Decision::BLOCK,
                AttackType::CORS,
                "Invalid or insecure origin."
            };
        }

        if (policy.allowedOrigins.count(origin) == 0) {
            return {
                Decision::BLOCK,
                AttackType::CORS,
                "Origin not present in allowlist."
            };
        }

        if (
            policy.allowedMethods.count(
                Validator::uppercase(method)
            ) == 0
        ) {
            return {
                Decision::BLOCK,
                AttackType::CORS,
                "HTTP method not allowed."
            };
        }

        return {
            Decision::ALLOW,
            AttackType::CORS,
            "Origin and method authorized."
        };
    }
};

// ============================================================
// Security Headers
// ============================================================

class SecurityHeaders {
public:

    static std::map<std::string, std::string> build() {
        return {
            {
                "Content-Security-Policy",
                "default-src 'self'; script-src 'self'; "
                "object-src 'none'; base-uri 'self'; "
                "frame-ancestors 'none'; form-action 'self'"
            },
            {
                "Strict-Transport-Security",
                "max-age=31536000; includeSubDomains"
            },
            {"X-Content-Type-Options", "nosniff"},
            {"X-Frame-Options", "DENY"},
            {
                "Referrer-Policy",
                "strict-origin-when-cross-origin"
            },
            {
                "Permissions-Policy",
                "camera=(), microphone=(), geolocation=()"
            },
            {"Cross-Origin-Opener-Policy", "same-origin"},
            {"Cross-Origin-Resource-Policy", "same-origin"},
            {"Cache-Control", "no-store"}
        };
    }
};

// ============================================================
// Central Repository of Security Decisions
// ============================================================

class SecurityEngine {
private:

    SecurityPolicy policy;
    CORSPolicy cors;
    CSRFProtection csrf;

    std::vector<SecurityEvent> events;

    void record(
        AttackType type,
        Decision decision,
        const std::string& message
    ) {
        events.push_back({type, decision, message});
    }

public:

    SecurityEngine()
        : cors(policy) {}

    SecurityResult evaluate(const Request& request) {
        if (!Validator::validText(request.userInput)) {
            SecurityResult result{
                Decision::BLOCK,
                AttackType::XSS,
                "Input validation failed."
            };

            record(
                result.attack,
                result.decision,
                result.reason
            );

            return result;
        }

        if (
            policy.requireHTTPS &&
            !Validator::validHTTPSOrigin(request.origin)
        ) {
            SecurityResult result{
                Decision::BLOCK,
                AttackType::CORS,
                "HTTPS origin required."
            };

            record(result.attack, result.decision, result.reason);
            return result;
        }

        if (request.framed && policy.blockFraming) {
            SecurityResult result{
                Decision::BLOCK,
                AttackType::Clickjacking,
                "Framing is prohibited."
            };

            record(result.attack, result.decision, result.reason);
            return result;
        }

        if (
            request.cookieBasedAuthentication &&
            request.method != "GET" &&
            request.method != "HEAD" &&
            request.method != "OPTIONS" &&
            policy.requireCSRF
        ) {
            try {
                csrf.verify(
                    request.sessionId,
                    request.csrfToken
                );
            } catch (const SecurityException& error) {
                SecurityResult result{
                    Decision::BLOCK,
                    AttackType::CSRF,
                    error.what()
                };

                record(result.attack, result.decision, result.reason);
                return result;
            }
        }

        if (!request.origin.empty()) {
            SecurityResult result = cors.evaluate(
                request.origin,
                request.method
            );

            if (result.decision == Decision::BLOCK) {
                record(
                    result.attack,
                    result.decision,
                    result.reason
                );

                return result;
            }
        }

        SecurityResult result{
            Decision::ALLOW,
            AttackType::SecurityHeaders,
            "Request passed configured security policies."
        };

        record(result.attack, result.decision, result.reason);
        return result;
    }

    void addSession(const Session& session) {
        csrf.registerSession(session);
    }

    std::map<std::string, std::string> headers() const {
        return SecurityHeaders::build();
    }

    void report() const {
        std::cout << "\nSECURITY EVENT REPORT\n";

        for (const auto& event : events) {
            std::cout
                << "Decision: "
                << (event.decision == Decision::ALLOW
                    ? "ALLOW" : "BLOCK")
                << " | " << event.message << '\n';
        }
    }

    const std::vector<SecurityEvent>& getEvents() const {
        return events;
    }
};

// ============================================================
// Automated Tests
// ============================================================

void runTests() {
    SecurityEngine engine;

    const std::string escaped = XSSProtection::escapeHTML(
        "<script>alert(1)</script>"
    );

    if (escaped.find("<script>") != std::string::npos) {
        throw std::runtime_error("XSS test failed.");
    }

    if (!Validator::validIdentifier("123")) {
        throw std::runtime_error("Identifier test failed.");
    }

    if (Validator::validIdentifier("1 OR 1=1")) {
        throw std::runtime_error("SQL validation test failed.");
    }

    SafeQuery query(
        "SELECT id FROM users WHERE username = $1"
    );

    query.bind("alice");

    if (!query.ready()) {
        throw std::runtime_error("Query binding test failed.");
    }

    bool injectionBlocked = false;

    try {
        SafeQuery unsafe("SELECT * FROM users; DROP TABLE users");
    } catch (const SecurityException&) {
        injectionBlocked = true;
    }

    if (!injectionBlocked) {
        throw std::runtime_error("Unsafe SQL test failed.");
    }

    SecurityPolicy policy;
    CORSPolicy cors(policy);

    if (
        cors.evaluate(
            "https://app.example.com",
            "GET"
        ).decision != Decision::ALLOW
    ) {
        throw std::runtime_error("CORS allow test failed.");
    }

    if (
        cors.evaluate(
            "https://attacker.example",
            "GET"
        ).decision != Decision::BLOCK
    ) {
        throw std::runtime_error("CORS deny test failed.");
    }

    if (SecurityHeaders::build().count("X-Frame-Options") == 0) {
        throw std::runtime_error("Clickjacking test failed.");
    }

    std::cout << "All C++17 security tests passed.\n";
}

// ============================================================
// Demonstration
// ============================================================

int main() {
    try {
        runTests();

        SecurityEngine engine;

        const auto now = CSRFProtection::currentTime();

        engine.addSession({
            "session-001",
            "secure-csrf-token-001",
            now,
            101
        });

        Request safeRequest{
            "https://app.example.com",
            "GET",
            "application/json",
            "",
            "",
            "normal search",
            true,
            false,
            false
        };

        Request csrfAttack{
            "https://app.example.com",
            "POST",
            "application/json",
            "session-001",
            "wrong-token",
            "transfer funds",
            true,
            true,
            false
        };

        Request framingAttack{
            "https://app.example.com",
            "GET",
            "text/html",
            "",
            "",
            "page request",
            false,
            false,
            true
        };

        const std::array<Request, 3> requests{
            safeRequest,
            csrfAttack,
            framingAttack
        };

        std::cout << "\nREQUEST POLICY EVALUATION\n";

        for (const auto& request : requests) {
            const auto result = engine.evaluate(request);

            std::cout
                << (result.decision == Decision::ALLOW
                    ? "ALLOW" : "BLOCK")
                << ": "
                << result.reason << '\n';
        }

        std::cout << "\nHTTP SECURITY HEADERS\n";

        for (const auto& [name, value] : engine.headers()) {
            std::cout << name << ": " << value << '\n';
        }

        engine.report();

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }
}
