"use strict";

/*
 * Web Security Laboratory
 * Runtime: Node.js 18+
 *
 * Implements:
 * XSS, CSRF, SQL injection prevention principles,
 * CORS, clickjacking, security headers, and
 * event-driven request policy enforcement.
 *
 * Dependencies: Node.js standard library only.
 */

const http = require("node:http");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");

// ============================================================
// Configuration
// ============================================================

const CONFIG = Object.freeze({
    host: "127.0.0.1",
    port: 8080,
    allowedOrigins: new Set([
        "https://app.example.com",
        "https://admin.example.com"
    ]),
    maximumBodySize: 16384,
    sessionLifetime: 30 * 60 * 1000
});

class SecurityError extends Error {}
class ValidationError extends SecurityError {}
class AuthorizationError extends SecurityError {}

// ============================================================
// Security Event Bus
// ============================================================

class SecurityEventBus {

    #listeners = new Map();

    subscribe(eventName, callback) {
        if (typeof callback !== "function") {
            throw new ValidationError("Invalid event handler.");
        }

        if (!this.#listeners.has(eventName)) {
            this.#listeners.set(eventName, new Set());
        }

        this.#listeners.get(eventName).add(callback);

        return () => this.#listeners.get(eventName)?.delete(callback);
    }

    publish(eventName, payload) {
        for (const listener of this.#listeners.get(eventName) ?? []) {
            try {
                listener(Object.freeze({ ...payload }));
            } catch (error) {
                console.error("Event handler failure:", error.message);
            }
        }
    }
}

const eventBus = new SecurityEventBus();

eventBus.subscribe("security.violation", event => {
    console.warn(JSON.stringify({
        timestamp: new Date().toISOString(),
        ...event
    }));
});

// ============================================================
// Input Validation
// ============================================================

class Validator {

    static text(value, maximum = 2000) {
        if (typeof value !== "string") {
            throw new ValidationError("Expected string.");
        }

        if (value.length > maximum || value.includes("\0")) {
            throw new ValidationError("Invalid input length or content.");
        }

        return value;
    }

    static origin(value) {
        if (typeof value !== "string" || value.length > 2048) {
            throw new ValidationError("Invalid origin.");
        }

        let parsed;

        try {
            parsed = new URL(value);
        } catch {
            throw new ValidationError("Malformed origin.");
        }

        if (
            parsed.protocol !== "https:" ||
            parsed.username ||
            parsed.password ||
            parsed.pathname !== "/" ||
            parsed.search ||
            parsed.hash
        ) {
            throw new ValidationError("Invalid origin format.");
        }

        return parsed.origin;
    }

    static identifier(value) {
        if (!/^[1-9]\d{0,17}$/.test(String(value))) {
            throw new ValidationError("Invalid identifier.");
        }

        return Number(value);
    }
}

// ============================================================
// XSS Protection
// ============================================================

class XSSProtection {

    static escapeHTML(value) {
        return Validator.text(value).replace(/[&<>"']/g, character => ({
            "&": "&amp;",
            "<": "&lt;",
            ">": "&gt;",
            '"': "&quot;",
            "'": "&#x27;"
        })[character]);
    }

    static renderComment(username, comment) {
        return [
            "<article>",
            `<strong>${this.escapeHTML(username)}</strong>`,
            `<p>${this.escapeHTML(comment)}</p>`,
            "</article>"
        ].join("");
    }

    static validateRedirect(value) {
        const parsed = new URL(value);

        if (
            parsed.protocol !== "https:" ||
            parsed.origin !== "https://app.example.com"
        ) {
            throw new ValidationError("Unsafe redirect destination.");
        }

        return parsed.href;
    }
}

// ============================================================
// CSRF Protection
// ============================================================

class CSRFProtection {

    #sessions = new Map();

    createSession(userId) {
        const id = Validator.identifier(userId);

        const session = Object.freeze({
            id: crypto.randomBytes(32).toString("hex"),
            userId: id,
            token: crypto.randomBytes(32).toString("hex"),
            createdAt: Date.now()
        });

        this.#sessions.set(session.id, session);

        return session;
    }

    verify(sessionId, token) {
        const session = this.#sessions.get(sessionId);

        if (!session) {
            throw new AuthorizationError("Unknown session.");
        }

        if (Date.now() - session.createdAt > CONFIG.sessionLifetime) {
            this.#sessions.delete(sessionId);
            throw new AuthorizationError("Session expired.");
        }

        if (
            typeof token !== "string" ||
            !/^[a-f0-9]{64}$/.test(token)
        ) {
            throw new AuthorizationError("Invalid CSRF token.");
        }

        const expected = Buffer.from(session.token, "hex");
        const supplied = Buffer.from(token, "hex");

        if (!crypto.timingSafeEqual(expected, supplied)) {
            eventBus.publish("security.violation", {
                type: "CSRF",
                blocked: true
            });

            throw new AuthorizationError("CSRF verification failed.");
        }

        return true;
    }

    revoke(sessionId) {
        return this.#sessions.delete(sessionId);
    }
}

// ============================================================
// SQL Injection Protection
// ============================================================

class ParameterizedQueryEngine {

    #users = new Map();

    constructor() {
        this.#users.set(1, Object.freeze({
            id: 1,
            username: "alice",
            email: "alice@example.com"
        }));

        this.#users.set(2, Object.freeze({
            id: 2,
            username: "bob",
            email: "bob@example.com"
        }));
    }

    findByUsername(username) {
        const validated = Validator.text(username, 100);

        // The production SQL equivalent is:
        // SELECT id, username, email FROM users WHERE username = $1
        // The value must be bound as a parameter by the database driver.
        return [...this.#users.values()].find(
            user => user.username === validated
        ) ?? null;
    }

    findById(identifier) {
        return this.#users.get(
            Validator.identifier(identifier)
        ) ?? null;
    }
}

// ============================================================
// CORS Policy Engine
// ============================================================

class CORSPolicy {

    evaluate(origin, requestedMethod = "GET") {
        const normalized = Validator.origin(origin);

        if (!CONFIG.allowedOrigins.has(normalized)) {
            eventBus.publish("security.violation", {
                type: "CORS",
                blocked: true,
                origin: normalized
            });

            throw new AuthorizationError("Origin not allowed.");
        }

        const methods = new Set(["GET", "POST", "PUT", "DELETE"]);

        if (!methods.has(requestedMethod.toUpperCase())) {
            throw new AuthorizationError("HTTP method not allowed.");
        }

        return {
            "Access-Control-Allow-Origin": normalized,
            "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE",
            "Access-Control-Allow-Headers": "Content-Type, X-CSRF-Token",
            "Access-Control-Allow-Credentials": "true",
            "Access-Control-Max-Age": "600",
            "Vary": "Origin"
        };
    }
}

// ============================================================
// Security Headers
// ============================================================

class SecurityHeaders {

    static build() {
        return {
            "Content-Security-Policy":
                "default-src 'self'; script-src 'self'; " +
                "style-src 'self'; img-src 'self' data:; " +
                "object-src 'none'; base-uri 'self'; " +
                "form-action 'self'; frame-ancestors 'none'",

            "Strict-Transport-Security":
                "max-age=31536000; includeSubDomains",

            "X-Content-Type-Options": "nosniff",

            "X-Frame-Options": "DENY",

            "Referrer-Policy":
                "strict-origin-when-cross-origin",

            "Permissions-Policy":
                "camera=(), microphone=(), geolocation=()",

            "Cross-Origin-Opener-Policy": "same-origin",

            "Cross-Origin-Resource-Policy": "same-origin",

            "Cache-Control": "no-store",

            "X-Permitted-Cross-Domain-Policies": "none"
        };
    }
}

// ============================================================
// Request Processing
// ============================================================

class RequestSecurityMiddleware {

    constructor() {
        this.csrf = new CSRFProtection();
        this.cors = new CORSPolicy();
    }

    evaluate(request) {
        const headers = SecurityHeaders.build();
        const origin = request.headers.origin;

        if (origin) {
            Object.assign(
                headers,
                this.cors.evaluate(
                    origin,
                    request.headers["access-control-request-method"] ||
                    request.method
                )
            );
        }

        const safeMethods = new Set(["GET", "HEAD", "OPTIONS"]);

        if (
            !safeMethods.has(request.method) &&
            request.url !== "/api/session"
        ) {
            const cookies = parseCookies(request.headers.cookie || "");
            const sessionId = cookies.session;
            const token = request.headers["x-csrf-token"];

            this.csrf.verify(sessionId, token);
        }

        return headers;
    }
}

function parseCookies(header) {
    const result = Object.create(null);

    for (const item of header.split(";")) {
        const separator = item.indexOf("=");

        if (separator < 1) continue;

        const key = item.slice(0, separator).trim();
        const value = item.slice(separator + 1).trim();

        if (/^[a-zA-Z0-9_-]+$/.test(key)) {
            result[key] = decodeURIComponent(value);
        }
    }

    return result;
}

// ============================================================
// HTTP Server
// ============================================================

const middleware = new RequestSecurityMiddleware();
const users = new ParameterizedQueryEngine();

function sendJSON(response, status, data, headers = {}) {
    response.writeHead(status, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
        ...SecurityHeaders.build(),
        ...headers
    });

    response.end(JSON.stringify(data));
}

function readBody(request) {
    return new Promise((resolve, reject) => {
        let body = "";
        let size = 0;

        request.on("data", chunk => {
            size += chunk.length;

            if (size > CONFIG.maximumBodySize) {
                reject(new ValidationError("Request body too large."));
                request.destroy();
                return;
            }

            body += chunk.toString("utf8");
        });

        request.on("end", () => {
            try {
                resolve(body ? JSON.parse(body) : {});
            } catch {
                reject(new ValidationError("Invalid JSON body."));
            }
        });

        request.on("error", reject);
    });
}

const server = http.createServer(async (request, response) => {
    try {
        const headers = middleware.evaluate(request);

        if (request.method === "OPTIONS") {
            response.writeHead(204, headers);
            response.end();
            return;
        }

        const path = new URL(
            request.url,
            `http://${request.headers.host || "localhost"}`
        ).pathname;

        if (path === "/health" && request.method === "GET") {
            sendJSON(response, 200, { status: "healthy" }, headers);
            return;
        }

        if (path === "/api/users" && request.method === "GET") {
            const user = users.findByUsername(
                request.headers["x-user-search"] || ""
            );

            sendJSON(response, 200, { user }, headers);
            return;
        }

        if (path === "/api/comments" && request.method === "POST") {
            const body = await readBody(request);

            const html = XSSProtection.renderComment(
                body.username,
                body.comment
            );

            sendJSON(response, 201, {
                safeHTML: html
            }, headers);

            return;
        }

        sendJSON(response, 404, {
            error: "Resource not found."
        }, headers);

    } catch (error) {
        const status =
            error instanceof ValidationError ? 400 :
            error instanceof AuthorizationError ? 403 : 500;

        if (status === 500) {
            console.error(error);
        }

        sendJSON(response, status, {
            error: status === 500
                ? "Internal server error."
                : error.message
        });
    }
});

// ============================================================
// Automated Tests
// ============================================================

function runTests() {
    const escaped = XSSProtection.renderComment(
        "alice",
        "<script>alert(1)</script>"
    );

    assert.equal(escaped.includes("<script>"), false);
    assert.equal(escaped.includes("&lt;script&gt;"), true);

    assert.equal(
        users.findByUsername("' OR 1=1 --"),
        null
    );

    assert.equal(users.findByUsername("alice").id, 1);

    assert.throws(
        () => Validator.identifier("1 OR 1=1"),
        ValidationError
    );

    const session = middleware.csrf.createSession(10);

    assert.equal(
        middleware.csrf.verify(session.id, session.token),
        true
    );

    assert.throws(
        () => middleware.csrf.verify(session.id, "invalid"),
        AuthorizationError
    );

    const corsHeaders = middleware.cors.evaluate(
        "https://app.example.com"
    );

    assert.equal(
        corsHeaders["Access-Control-Allow-Origin"],
        "https://app.example.com"
    );

    assert.throws(
        () => middleware.cors.evaluate("https://attacker.example"),
        AuthorizationError
    );

    assert.equal(
        SecurityHeaders.build()["X-Frame-Options"],
        "DENY"
    );

    assert.equal(
        SecurityHeaders.build()["X-Content-Type-Options"],
        "nosniff"
    );

    console.log("All JavaScript security tests passed.");
}

// ============================================================
// Entry Point
// ============================================================

if (require.main === module) {
    runTests();

    if (process.argv.includes("--server")) {
        server.listen(CONFIG.port, CONFIG.host, () => {
            console.log(
                `Security laboratory listening on http://${CONFIG.host}:${CONFIG.port}`
            );
        });

        server.on("error", error => {
            console.error("Server failure:", error.message);
            process.exitCode = 1;
        });
    } else {
        console.log("Use --server to start the HTTP server.");
    }
}

module.exports = {
    Validator,
    XSSProtection,
    CSRFProtection,
    ParameterizedQueryEngine,
    CORSPolicy,
    SecurityHeaders,
    RequestSecurityMiddleware
};
