"use strict";

/*
 * Authentication and Session Management
 * Node.js standard library only.
 *
 * Features:
 * - Registration and login
 * - Asynchronous scrypt password hashing
 * - Timing-safe password verification
 * - Session token rotation
 * - Hashed session-token storage
 * - Cookie parsing and creation
 * - Account lockout
 * - Password change and session revocation
 * - Event-driven authentication audit events
 */

const crypto = require("node:crypto");
const assert = require("node:assert/strict");
const { EventEmitter } = require("node:events");
const { promisify } = require("node:util");

const scrypt = promisify(crypto.scrypt);

const CONFIG = Object.freeze({
    saltLength: 16,
    keyLength: 64,
    cost: 16384,
    blockSize: 8,
    parallelization: 1,
    maxMemory: 64 * 1024 * 1024,
    sessionLifetime: 30 * 60 * 1000,
    maxFailedAttempts: 5,
    lockDuration: 5 * 60 * 1000,
    cookieName: "session_id"
});

class AuthenticationError extends Error {}
class ValidationError extends AuthenticationError {}
class AccountExistsError extends AuthenticationError {}
class InvalidCredentialsError extends AuthenticationError {}
class SessionExpiredError extends AuthenticationError {}

// ============================================================
// Validation
// ============================================================

class Validator {
    static email(value) {
        if (typeof value !== "string") {
            throw new ValidationError("Email must be text.");
        }

        const email = value.trim().toLowerCase();

        if (
            email.length > 254 ||
            !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)
        ) {
            throw new ValidationError("Invalid email.");
        }

        return email;
    }

    static password(value) {
        if (typeof value !== "string") {
            throw new ValidationError("Password must be text.");
        }

        if (value.length < 12 || value.length > 1024) {
            throw new ValidationError(
                "Password length must be between 12 and 1024."
            );
        }

        if (value.includes("\0")) {
            throw new ValidationError("Invalid password.");
        }
    }
}

// ============================================================
// Password hashing
// ============================================================

class PasswordHasher {
    async hash(password) {
        Validator.password(password);

        const salt = crypto.randomBytes(CONFIG.saltLength);

        const derivedKey = await scrypt(
            password,
            salt,
            CONFIG.keyLength,
            {
                N: CONFIG.cost,
                r: CONFIG.blockSize,
                p: CONFIG.parallelization,
                maxmem: CONFIG.maxMemory
            }
        );

        return [
            "scrypt",
            CONFIG.cost,
            CONFIG.blockSize,
            CONFIG.parallelization,
            salt.toString("base64"),
            derivedKey.toString("base64")
        ].join("$");
    }

    async verify(password, storedHash) {
        try {
            const parts = storedHash.split("$");

            if (parts.length !== 6 || parts[0] !== "scrypt") {
                return false;
            }

            const [, n, r, p, saltEncoded, keyEncoded] = parts;

            const N = Number(n);
            const R = Number(r);
            const P = Number(p);

            if (
                !Number.isSafeInteger(N) ||
                !Number.isSafeInteger(R) ||
                !Number.isSafeInteger(P) ||
                N !== CONFIG.cost ||
                R !== CONFIG.blockSize ||
                P !== CONFIG.parallelization
            ) {
                return false;
            }

            const salt = Buffer.from(saltEncoded, "base64");
            const expected = Buffer.from(keyEncoded, "base64");

            if (
                salt.length !== CONFIG.saltLength ||
                expected.length !== CONFIG.keyLength
            ) {
                return false;
            }

            const actual = await scrypt(
                password,
                salt,
                CONFIG.keyLength,
                {
                    N,
                    r: R,
                    p: P,
                    maxmem: CONFIG.maxMemory
                }
            );

            return crypto.timingSafeEqual(actual, expected);

        } catch {
            return false;
        }
    }
}

// ============================================================
// In-memory repositories
// ============================================================

class UserRepository {
    constructor() {
        this.byEmail = new Map();
        this.byId = new Map();
    }

    create(email, passwordHash) {
        if (this.byEmail.has(email)) {
            throw new AccountExistsError("Account already exists.");
        }

        const user = {
            id: crypto.randomUUID(),
            email,
            passwordHash,
            status: "ACTIVE",
            failedAttempts: 0,
            lockedUntil: 0,
            createdAt: Date.now()
        };

        this.byEmail.set(email, user);
        this.byId.set(user.id, user);

        return user;
    }

    findByEmail(email) {
        return this.byEmail.get(email) ?? null;
    }

    findById(id) {
        return this.byId.get(id) ?? null;
    }
}

// ============================================================
// Session repository
// ============================================================

class SessionRepository {
    constructor() {
        this.sessions = new Map();
    }

    static hashToken(token) {
        return crypto
            .createHash("sha256")
            .update(token)
            .digest("hex");
    }

    create(userId) {
        const token = crypto.randomBytes(32).toString("base64url");
        const tokenHash = SessionRepository.hashToken(token);

        const now = Date.now();

        const session = {
            id: crypto.randomUUID(),
            tokenHash,
            userId,
            createdAt: now,
            expiresAt: now + CONFIG.sessionLifetime,
            lastAccessed: now,
            revoked: false
        };

        this.sessions.set(tokenHash, session);

        return { token, session };
    }

    find(token) {
        if (typeof token !== "string" || token.length > 256) {
            return null;
        }

        return this.sessions.get(
            SessionRepository.hashToken(token)
        ) ?? null;
    }

    revoke(token) {
        const session = this.find(token);

        if (!session || session.revoked) {
            return false;
        }

        session.revoked = true;
        return true;
    }

    revokeAll(userId) {
        let count = 0;

        for (const session of this.sessions.values()) {
            if (session.userId === userId && !session.revoked) {
                session.revoked = true;
                count++;
            }
        }

        return count;
    }

    cleanup() {
        const now = Date.now();
        let removed = 0;

        for (const [key, session] of this.sessions) {
            if (session.revoked || now >= session.expiresAt) {
                this.sessions.delete(key);
                removed++;
            }
        }

        return removed;
    }
}

// ============================================================
// Cookie utilities
// ============================================================

class CookieManager {
    static create(token) {
        const maxAge = Math.floor(
            CONFIG.sessionLifetime / 1000
        );

        return [
            `${CONFIG.cookieName}=${token}`,
            `Max-Age=${maxAge}`,
            "Path=/",
            "HttpOnly",
            "Secure",
            "SameSite=Strict"
        ].join("; ");
    }

    static clear() {
        return [
            `${CONFIG.cookieName}=`,
            "Max-Age=0",
            "Path=/",
            "HttpOnly",
            "Secure",
            "SameSite=Strict"
        ].join("; ");
    }

    static extract(header) {
        if (
            typeof header !== "string" ||
            header.length > 8192
        ) {
            return null;
        }

        const parts = header.split(";");

        for (const part of parts) {
            const separator = part.indexOf("=");

            if (separator === -1) continue;

            const key = part.slice(0, separator).trim();
            const value = part.slice(separator + 1).trim();

            if (key === CONFIG.cookieName) {
                return value || null;
            }
        }

        return null;
    }
}

// ============================================================
// Authentication service
// ============================================================

class AuthenticationService extends EventEmitter {
    constructor() {
        super();

        this.users = new UserRepository();
        this.sessions = new SessionRepository();
        this.hasher = new PasswordHasher();

        this.dummyHash = null;
    }

    async initialize() {
        this.dummyHash = await this.hasher.hash(
            "DummyPasswordForTimingProtection123!"
        );
    }

    emitAudit(event, data = {}) {
        // Never emit passwords, password hashes, or session tokens.
        this.emit("audit", {
            event,
            timestamp: new Date().toISOString(),
            ...data
        });
    }

    async register(email, password) {
        const normalized = Validator.email(email);
        Validator.password(password);

        const passwordHash = await this.hasher.hash(password);

        const user = this.users.create(
            normalized,
            passwordHash
        );

        this.emitAudit("ACCOUNT_REGISTERED", {
            userId: user.id
        });

        return {
            id: user.id,
            email: user.email
        };
    }

    async login(email, password) {
        const normalized = Validator.email(email);

        if (typeof password !== "string") {
            throw new InvalidCredentialsError(
                "Invalid credentials."
            );
        }

        const user = this.users.findByEmail(normalized);

        if (!user) {
            await this.hasher.verify(password, this.dummyHash);

            throw new InvalidCredentialsError(
                "Invalid credentials."
            );
        }

        if (user.status !== "ACTIVE") {
            throw new AuthenticationError("Account unavailable.");
        }

        const now = Date.now();

        if (now < user.lockedUntil) {
            throw new AuthenticationError(
                "Account temporarily locked."
            );
        }

        const valid = await this.hasher.verify(
            password,
            user.passwordHash
        );

        if (!valid) {
            user.failedAttempts++;

            if (
                user.failedAttempts >= CONFIG.maxFailedAttempts
            ) {
                user.lockedUntil = now + CONFIG.lockDuration;
                user.failedAttempts = 0;

                this.emitAudit("ACCOUNT_LOCKED", {
                    userId: user.id
                });
            }

            throw new InvalidCredentialsError(
                "Invalid credentials."
            );
        }

        user.failedAttempts = 0;
        user.lockedUntil = 0;

        const result = this.sessions.create(user.id);

        this.emitAudit("LOGIN_SUCCESS", {
            userId: user.id,
            sessionId: result.session.id
        });

        return result;
    }

    authenticate(token) {
        const session = this.sessions.find(token);

        if (!session || session.revoked) {
            throw new AuthenticationError("Invalid session.");
        }

        if (Date.now() >= session.expiresAt) {
            session.revoked = true;
            throw new SessionExpiredError("Session expired.");
        }

        const user = this.users.findById(session.userId);

        if (!user || user.status !== "ACTIVE") {
            session.revoked = true;
            throw new AuthenticationError("Account unavailable.");
        }

        session.lastAccessed = Date.now();

        return {
            id: user.id,
            email: user.email
        };
    }

    logout(token) {
        const session = this.sessions.find(token);

        const result = this.sessions.revoke(token);

        if (result && session) {
            this.emitAudit("LOGOUT", {
                userId: session.userId
            });
        }

        return result;
    }

    async changePassword(token, currentPassword, newPassword) {
        const identity = this.authenticate(token);
        const user = this.users.findById(identity.id);

        const valid = await this.hasher.verify(
            currentPassword,
            user.passwordHash
        );

        if (!valid) {
            throw new InvalidCredentialsError(
                "Invalid current password."
            );
        }

        Validator.password(newPassword);

        user.passwordHash = await this.hasher.hash(newPassword);

        this.sessions.revokeAll(user.id);

        this.emitAudit("PASSWORD_CHANGED", {
            userId: user.id
        });
    }

    disableAccount(userId) {
        const user = this.users.findById(userId);

        if (!user) {
            throw new AuthenticationError("Account not found.");
        }

        user.status = "DISABLED";
        this.sessions.revokeAll(userId);

        this.emitAudit("ACCOUNT_DISABLED", {
            userId
        });
    }
}

// ============================================================
// Execution and tests
// ============================================================

async function main() {
    const auth = new AuthenticationService();

    auth.on("audit", event => {
        process.stdout.write(
            `[AUDIT] ${JSON.stringify(event)}\n`
        );
    });

    await auth.initialize();

    const user = await auth.register(
        "developer@example.com",
        "StrongPassword123!"
    );

    assert.equal(user.email, "developer@example.com");

    console.log("\nRegistration successful:", user.email);

    const login = await auth.login(
        "developer@example.com",
        "StrongPassword123!"
    );

    console.log("Login successful.");

    const cookie = CookieManager.create(login.token);

    assert.ok(cookie.includes("HttpOnly"));
    assert.ok(cookie.includes("Secure"));

    console.log("Secure cookie:", cookie);

    const extracted = CookieManager.extract(cookie);

    assert.equal(extracted, login.token);

    const identity = auth.authenticate(extracted);

    assert.equal(identity.id, user.id);

    console.log("Authenticated:", identity.email);

    assert.equal(auth.logout(login.token), true);

    assert.throws(
        () => auth.authenticate(login.token),
        AuthenticationError
    );

    console.log("Logout successful.");

    assert.equal(
        auth.sessions.revoke(login.token),
        false
    );

    await assert.rejects(
        () => auth.login(
            "developer@example.com",
            "IncorrectPassword123!"
        ),
        InvalidCredentialsError
    );

    await assert.rejects(
        () => auth.register(
            "developer@example.com",
            "AnotherStrongPassword123!"
        ),
        AccountExistsError
    );

    console.log("\nAll authentication tests passed.");
    console.log("Expired or revoked sessions:", auth.sessions.cleanup());

    console.log("Logout cookie:", CookieManager.clear());
}

main().catch(error => {
    console.error("Authentication failure:", error.message);
    process.exitCode = 1;
});
