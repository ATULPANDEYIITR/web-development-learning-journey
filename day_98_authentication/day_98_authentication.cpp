#include <algorithm>
#include <chrono>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <random>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Enterprise Authentication Workflow Engine
 *
 * Models:
 * - Account registration
 * - Password-hash verification through an injected interface
 * - Login and failed-login handling
 * - Session lifecycle
 * - Cookie security attributes
 * - Account disabling
 * - Password-change invalidation
 *
 * C++17 has no built-in cryptographic password hashing facility.
 * The PasswordHasher interface therefore separates the authentication
 * engine from its cryptographic implementation.
 *
 * The demonstration uses an explicitly non-production test verifier.
 * A production adapter must use a vetted Argon2id, scrypt, or
 * PBKDF2 implementation.
 */

using namespace std;
using Clock = chrono::system_clock;
using TimePoint = Clock::time_point;

// ============================================================
// Exceptions
// ============================================================

class AuthenticationError : public runtime_error {
public:
    using runtime_error::runtime_error;
};

class ValidationError : public AuthenticationError {
public:
    using AuthenticationError::AuthenticationError;
};

// ============================================================
// Domain types
// ============================================================

enum class AccountStatus {
    ACTIVE,
    LOCKED,
    DISABLED
};

enum class SessionStatus {
    ACTIVE,
    EXPIRED,
    REVOKED
};

enum class AuthenticationResult {
    SUCCESS,
    INVALID_CREDENTIALS,
    ACCOUNT_LOCKED,
    ACCOUNT_DISABLED
};

struct PasswordRecord {
    string encoded;
    string algorithm;
};

struct Account {
    string id;
    string email;
    PasswordRecord password;
    AccountStatus status = AccountStatus::ACTIVE;
    int failedAttempts = 0;
    TimePoint lockedUntil{};
    TimePoint createdAt;
};

struct Session {
    string id;
    string tokenHash;
    string userId;
    TimePoint createdAt;
    TimePoint expiresAt;
    TimePoint lastAccessed;
    SessionStatus status = SessionStatus::ACTIVE;
};

struct CookiePolicy {
    bool httpOnly = true;
    bool secure = true;
    bool sameSiteStrict = true;
    string path = "/";
    int maxAgeSeconds = 1800;
};

// ============================================================
// Input validation
// ============================================================

class Validator {
public:
    static string normalizeEmail(const string& email) {
        if (email.empty() || email.size() > 254) {
            throw ValidationError("Invalid email.");
        }

        string normalized = email;

        transform(
            normalized.begin(),
            normalized.end(),
            normalized.begin(),
            [](unsigned char c) {
                return static_cast<char>(tolower(c));
            }
        );

        size_t at = normalized.find('@');

        if (
            at == string::npos ||
            at == 0 ||
            at == normalized.size() - 1 ||
            normalized.find('@', at + 1) != string::npos
        ) {
            throw ValidationError("Invalid email.");
        }

        if (normalized.find('.', at) == string::npos) {
            throw ValidationError("Invalid email domain.");
        }

        if (any_of(
            normalized.begin(),
            normalized.end(),
            [](unsigned char c) {
                return isspace(c) || c == '\0';
            }
        )) {
            throw ValidationError("Invalid email characters.");
        }

        return normalized;
    }

    static void validatePassword(const string& password) {
        if (password.size() < 12 || password.size() > 1024) {
            throw ValidationError("Invalid password length.");
        }
    }
};

// ============================================================
// Cryptographic abstraction
// ============================================================

class PasswordHasher {
public:
    virtual ~PasswordHasher() = default;

    virtual PasswordRecord hash(
        const string& password
    ) const = 0;

    virtual bool verify(
        const string& password,
        const PasswordRecord& record
    ) const = 0;
};

/*
 * Test-only implementation.
 *
 * This is intentionally not cryptographic. It makes the program
 * independently executable while preventing accidental confusion
 * between a demonstration verifier and secure password hashing.
 */

class DemonstrationHasher final : public PasswordHasher {
private:
    static string encode(const string& value) {
        // Demonstration encoding only. Never use for real accounts.
        uint64_t state = 1469598103934665603ULL;

        for (unsigned char c : value) {
            state ^= c;
            state *= 1099511628211ULL;
        }

        ostringstream output;
        output << hex << setw(16) << setfill('0') << state;

        return output.str();
    }

public:
    PasswordRecord hash(const string& password) const override {
        return {
            encode(password),
            "DEMONSTRATION_ONLY"
        };
    }

    bool verify(
        const string& password,
        const PasswordRecord& record
    ) const override {
        if (record.algorithm != "DEMONSTRATION_ONLY") {
            return false;
        }

        return encode(password) == record.encoded;
    }
};

// ============================================================
// Account repository
// ============================================================

class AccountRepository {
private:
    unordered_map<string, Account> accounts;
    unordered_map<string, string> emailIndex;

public:
    bool exists(const string& email) const {
        return emailIndex.count(email) > 0;
    }

    Account& create(
        const string& email,
        const PasswordRecord& password
    ) {
        if (exists(email)) {
            throw AuthenticationError("Account already exists.");
        }

        static uint64_t sequence = 0;

        Account account;
        account.id = "USER-" + to_string(++sequence);
        account.email = email;
        account.password = password;
        account.createdAt = Clock::now();

        auto result = accounts.emplace(account.id, account);

        emailIndex[email] = account.id;

        return result.first->second;
    }

    Account* findByEmail(const string& email) {
        auto index = emailIndex.find(email);

        if (index == emailIndex.end()) {
            return nullptr;
        }

        return &accounts.at(index->second);
    }

    Account* findById(const string& id) {
        auto iterator = accounts.find(id);

        if (iterator == accounts.end()) {
            return nullptr;
        }

        return &iterator->second;
    }
};

// ============================================================
// Session repository
// ============================================================

class SessionRepository {
private:
    unordered_map<string, Session> sessions;

    static string generateToken() {
        static random_device random;
        static mt19937_64 generator(random());

        uniform_int_distribution<uint64_t> distribution;

        ostringstream output;

        output << hex
               << distribution(generator)
               << distribution(generator);

        return output.str();
    }

public:
    pair<string, Session> create(
        const string& userId,
        int lifetimeSeconds
    ) {
        if (lifetimeSeconds <= 0) {
            throw ValidationError("Invalid session lifetime.");
        }

        string token = generateToken();

        Session session;
        session.id = "SESSION-" + to_string(sessions.size() + 1);
        session.tokenHash = token;
        session.userId = userId;
        session.createdAt = Clock::now();
        session.expiresAt =
            session.createdAt + chrono::seconds(lifetimeSeconds);
        session.lastAccessed = session.createdAt;

        sessions.emplace(token, session);

        return {token, session};
    }

    Session* find(const string& token) {
        auto iterator = sessions.find(token);

        if (iterator == sessions.end()) {
            return nullptr;
        }

        return &iterator->second;
    }

    bool revoke(const string& token) {
        Session* session = find(token);

        if (!session || session->status != SessionStatus::ACTIVE) {
            return false;
        }

        session->status = SessionStatus::REVOKED;

        return true;
    }

    size_t revokeAll(const string& userId) {
        size_t count = 0;

        for (auto& entry : sessions) {
            Session& session = entry.second;

            if (
                session.userId == userId &&
                session.status == SessionStatus::ACTIVE
            ) {
                session.status = SessionStatus::REVOKED;
                ++count;
            }
        }

        return count;
    }

    Session* validate(const string& token) {
        Session* session = find(token);

        if (!session || session->status != SessionStatus::ACTIVE) {
            return nullptr;
        }

        if (Clock::now() >= session->expiresAt) {
            session->status = SessionStatus::EXPIRED;
            return nullptr;
        }

        session->lastAccessed = Clock::now();

        return session;
    }

    size_t cleanup() {
        size_t removed = 0;
        auto now = Clock::now();

        for (auto iterator = sessions.begin();
             iterator != sessions.end();) {

            if (
                iterator->second.status != SessionStatus::ACTIVE ||
                now >= iterator->second.expiresAt
            ) {
                iterator = sessions.erase(iterator);
                ++removed;
            } else {
                ++iterator;
            }
        }

        return removed;
    }
};

// ============================================================
// Authentication service
// ============================================================

class AuthenticationService {
private:
    AccountRepository accounts;
    SessionRepository sessions;

    const PasswordHasher& hasher;

    const int sessionLifetime = 1800;
    const int maxFailedAttempts = 5;
    const int lockDuration = 300;

public:
    explicit AuthenticationService(
        const PasswordHasher& passwordHasher
    ) : hasher(passwordHasher) {}

    Account& registerAccount(
        const string& email,
        const string& password
    ) {
        string normalized = Validator::normalizeEmail(email);

        Validator::validatePassword(password);

        PasswordRecord passwordRecord = hasher.hash(password);

        return accounts.create(normalized, passwordRecord);
    }

    pair<string, Session> login(
        const string& email,
        const string& password
    ) {
        string normalized = Validator::normalizeEmail(email);

        Account* account = accounts.findByEmail(normalized);

        if (!account) {
            throw AuthenticationError("Invalid credentials.");
        }

        if (account->status == AccountStatus::DISABLED) {
            throw AuthenticationError("Account disabled.");
        }

        auto now = Clock::now();

        if (now < account->lockedUntil) {
            throw AuthenticationError("Account temporarily locked.");
        }

        if (!hasher.verify(password, account->password)) {
            ++account->failedAttempts;

            if (account->failedAttempts >= maxFailedAttempts) {
                account->status = AccountStatus::LOCKED;

                account->lockedUntil =
                    now + chrono::seconds(lockDuration);

                account->failedAttempts = 0;
            }

            throw AuthenticationError("Invalid credentials.");
        }

        if (account->status == AccountStatus::LOCKED) {
            account->status = AccountStatus::ACTIVE;
        }

        account->failedAttempts = 0;

        return sessions.create(
            account->id,
            sessionLifetime
        );
    }

    Account& authenticate(const string& token) {
        Session* session = sessions.validate(token);

        if (!session) {
            throw AuthenticationError("Invalid or expired session.");
        }

        Account* account = accounts.findById(session->userId);

        if (
            !account ||
            account->status != AccountStatus::ACTIVE
        ) {
            sessions.revoke(token);

            throw AuthenticationError("Account unavailable.");
        }

        return *account;
    }

    bool logout(const string& token) {
        return sessions.revoke(token);
    }

    void changePassword(
        const string& token,
        const string& currentPassword,
        const string& newPassword
    ) {
        Account& account = authenticate(token);

        if (!hasher.verify(currentPassword, account.password)) {
            throw AuthenticationError("Invalid current password.");
        }

        Validator::validatePassword(newPassword);

        account.password = hasher.hash(newPassword);

        sessions.revokeAll(account.id);
    }

    void disableAccount(const string& userId) {
        Account* account = accounts.findById(userId);

        if (!account) {
            throw AuthenticationError("Account not found.");
        }

        account->status = AccountStatus::DISABLED;

        sessions.revokeAll(userId);
    }

    size_t cleanupSessions() {
        return sessions.cleanup();
    }
};

// ============================================================
// Cookie policy
// ============================================================

string createCookie(
    const string& token,
    const CookiePolicy& policy
) {
    if (token.empty() || policy.maxAgeSeconds <= 0) {
        throw ValidationError("Invalid cookie parameters.");
    }

    ostringstream cookie;

    cookie << "session_id=" << token
           << "; Path=" << policy.path
           << "; Max-Age=" << policy.maxAgeSeconds;

    if (policy.httpOnly) cookie << "; HttpOnly";
    if (policy.secure) cookie << "; Secure";
    if (policy.sameSiteStrict) cookie << "; SameSite=Strict";

    return cookie.str();
}

// ============================================================
// Main demonstration
// ============================================================

int main() {
    try {
        DemonstrationHasher testHasher;

        AuthenticationService authentication(testHasher);

        cout << "ENTERPRISE AUTHENTICATION ENGINE\n";
        cout << "================================\n";

        Account& account = authentication.registerAccount(
            "developer@example.com",
            "StrongPassword123!"
        );

        cout << "\nRegistration successful\n";
        cout << "Account ID: " << account.id << '\n';
        cout << "Email: " << account.email << '\n';

        auto login = authentication.login(
            "developer@example.com",
            "StrongPassword123!"
        );

        const string token = login.first;

        cout << "\nLogin successful\n";
        cout << "Session ID: " << login.second.id << '\n';

        CookiePolicy policy;

        cout << "Cookie: "
             << createCookie(token, policy)
             << '\n';

        Account& authenticated = authentication.authenticate(token);

        cout << "\nAuthenticated account: "
             << authenticated.email << '\n';

        authentication.logout(token);

        cout << "\nLogout completed\n";

        try {
            authentication.authenticate(token);
        } catch (const AuthenticationError& error) {
            cout << "Revoked session rejected: "
                 << error.what() << '\n';
        }

        cout << "\nPassword-change workflow\n";

        auto secondLogin = authentication.login(
            "developer@example.com",
            "StrongPassword123!"
        );

        authentication.changePassword(
            secondLogin.first,
            "StrongPassword123!",
            "NewEnterprisePassword456!"
        );

        cout << "Password changed successfully\n";

        try {
            authentication.authenticate(secondLogin.first);
        } catch (const AuthenticationError&) {
            cout << "Previous session invalidated\n";
        }

        cout << "\nAll demonstration operations completed.\n";

        return 0;

    } catch (const exception& error) {
        cerr << "Authentication error: "
             << error.what() << '\n';

        return 1;
    }
}
