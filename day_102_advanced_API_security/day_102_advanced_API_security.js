"use strict";

/*
 * Advanced API Security Engine
 * Runtime: Node.js 20+
 *
 * Features:
 * - Token-based authentication
 * - HMAC request signatures
 * - Asynchronous sliding-window rate limiting
 * - Schema validation
 * - Secret rotation and revocation
 * - Replay detection
 * - Idempotency
 * - API abuse detection
 * - IP-based restrictions
 * - Security event processing
 * - HTTP server with security middleware
 *
 * Standard Node.js modules only.
 */

const crypto = require("node:crypto");
const http = require("node:http");
const { EventEmitter } = require("node:events");

// ------------------------------------------------------
// Configuration
// ------------------------------------------------------

const CONFIG = Object.freeze({
    port: 8080,
    requestLimit: 10,
    windowMs: 60_000,
    maxBodyBytes: 16_384,
    maxRequestsInFlight: 100,
    timestampToleranceMs: 300_000,
    abuseThreshold: 5,
    blockDurationMs: 300_000,
    maxNonceEntries: 100_000,
    maxIdempotencyEntries: 100_000
});

class SecurityError extends Error {
    constructor(message, statusCode = 400, code = "SECURITY_ERROR") {
        super(message);
        this.name = "SecurityError";
        this.statusCode = statusCode;
        this.code = code;
    }
}

// ------------------------------------------------------
// Secret vault
// ------------------------------------------------------

class SecretVault {
    #clients = new Map();

    register(clientId, secret, scopes) {
        if (!/^[A-Za-z0-9_-]{3,64}$/.test(clientId)) {
            throw new SecurityError("Invalid client ID");
        }

        if (!Buffer.isBuffer(secret) || secret.length < 32) {
            throw new SecurityError("Secret must contain 32 bytes");
        }

        if (!Array.isArray(scopes) || scopes.length === 0) {
            throw new SecurityError("At least one scope is required");
        }

        if (this.#clients.has(clientId)) {
            throw new SecurityError("Client already exists", 409);
        }

        this.#clients.set(clientId, Object.freeze({
            clientId,
            secret: Buffer.from(secret),
            scopes: new Set(scopes),
            active: true,
            version: 1
        }));
    }

    get(clientId) {
        return this.#clients.get(clientId);
    }

    rotate(clientId, secret) {
        const current = this.#clients.get(clientId);

        if (!current) {
            throw new SecurityError("Unknown client", 404);
        }

        if (!Buffer.isBuffer(secret) || secret.length < 32) {
            throw new SecurityError("Invalid replacement secret");
        }

        this.#clients.set(clientId, Object.freeze({
            ...current,
            secret: Buffer.from(secret),
            version: current.version + 1
        }));
    }

    revoke(clientId) {
        const current = this.#clients.get(clientId);

        if (!current) {
            throw new SecurityError("Unknown client", 404);
        }

        this.#clients.set(clientId, Object.freeze({
            ...current,
            active: false
        }));
    }
}

// ------------------------------------------------------
// Request signing
// ------------------------------------------------------

class RequestSigner {
    static canonicalize(request) {
        const bodyHash = crypto
            .createHash("sha256")
            .update(request.body)
            .digest("hex");

        return [
            request.method.toUpperCase(),
            request.path,
            String(request.timestamp),
            request.nonce,
            bodyHash
        ].join("\n");
    }

    static sign(request, secret) {
        return crypto
            .createHmac("sha256", secret)
            .update(this.canonicalize(request))
            .digest("hex");
    }

    static verify(request, secret) {
        const supplied = Buffer.from(request.signature, "hex");
        const expected = Buffer.from(this.sign(request, secret), "hex");

        return supplied.length === expected.length &&
            crypto.timingSafeEqual(supplied, expected);
    }
}

// ------------------------------------------------------
// Sliding-window limiter
// ------------------------------------------------------

class SlidingWindowLimiter {
    #events = new Map();

    constructor(limit, windowMs) {
        this.limit = limit;
        this.windowMs = windowMs;
    }

    consume(identity, now = Date.now()) {
        let events = this.#events.get(identity);

        if (!events) {
            events = [];
            this.#events.set(identity, events);
        }

        while (events.length && events[0] <= now - this.windowMs) {
            events.shift();
        }

        if (events.length >= this.limit) {
            return {
                allowed: false,
                retryAfterMs: Math.max(
                    1,
                    events[0] + this.windowMs - now
                )
            };
        }

        events.push(now);

        return {
            allowed: true,
            remaining: this.limit - events.length
        };
    }

    cleanup(now = Date.now()) {
        for (const [identity, events] of this.#events) {
            while (events.length && events[0] <= now - this.windowMs) {
                events.shift();
            }

            if (events.length === 0) {
                this.#events.delete(identity);
            }
        }
    }
}

// ------------------------------------------------------
// Replay protection
// ------------------------------------------------------

class ReplayGuard {
    #nonces = new Map();

    accept(identity, nonce, expiry, now = Date.now()) {
        if (this.#nonces.size >= CONFIG.maxNonceEntries) {
            throw new SecurityError(
                "Replay store capacity reached",
                503
            );
        }

        for (const [key, expiresAt] of this.#nonces) {
            if (expiresAt <= now) {
                this.#nonces.delete(key);
            }
        }

        const key = `${identity}:${nonce}`;

        if (this.#nonces.has(key)) {
            return false;
        }

        this.#nonces.set(key, expiry);

        return true;
    }
}

// ------------------------------------------------------
// Abuse detector
// ------------------------------------------------------

class AbuseDetector {
    #failures = new Map();
    #blocked = new Map();

    isBlocked(identity, now = Date.now()) {
        const expiry = this.#blocked.get(identity);

        if (!expiry) {
            return false;
        }

        if (expiry <= now) {
            this.#blocked.delete(identity);
            return false;
        }

        return true;
    }

    failure(identity, now = Date.now()) {
        const count = (this.#failures.get(identity) || 0) + 1;

        if (count >= CONFIG.abuseThreshold) {
            this.#blocked.set(
                identity,
                now + CONFIG.blockDurationMs
            );
            this.#failures.delete(identity);
            return;
        }

        this.#failures.set(identity, count);
    }

    success(identity) {
        this.#failures.delete(identity);
    }
}

// ------------------------------------------------------
// Input validation
// ------------------------------------------------------

class RequestValidator {
    static validate(payload) {
        if (
            payload === null ||
            typeof payload !== "object" ||
            Array.isArray(payload)
        ) {
            throw new SecurityError("Expected a JSON object");
        }

        const allowed = new Set([
            "name",
            "email",
            "amount",
            "metadata"
        ]);

        for (const key of Object.keys(payload)) {
            if (!allowed.has(key)) {
                throw new SecurityError(`Unexpected field: ${key}`);
            }
        }

        if (
            typeof payload.name !== "string" ||
            payload.name.trim().length === 0 ||
            payload.name.length > 256
        ) {
            throw new SecurityError("Invalid name");
        }

        if (
            typeof payload.email !== "string" ||
            payload.email.length > 254 ||
            !/^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$/.test(
                payload.email
            )
        ) {
            throw new SecurityError("Invalid email");
        }

        if (
            typeof payload.amount !== "number" ||
            !Number.isFinite(payload.amount) ||
            payload.amount <= 0 ||
            payload.amount > 1_000_000
        ) {
            throw new SecurityError("Invalid amount");
        }

        const metadata = payload.metadata ?? {};

        if (
            metadata === null ||
            typeof metadata !== "object" ||
            Array.isArray(metadata) ||
            Object.keys(metadata).length > 10
        ) {
            throw new SecurityError("Invalid metadata");
        }

        for (const [key, value] of Object.entries(metadata)) {
            if (
                !/^[A-Za-z][A-Za-z0-9_]{0,39}$/.test(key) ||
                !(
                    typeof value === "string" ||
                    typeof value === "boolean" ||
                    typeof value === "number"
                ) ||
                typeof value === "number" && !Number.isFinite(value) ||
                typeof value === "string" && value.length > 100
            ) {
                throw new SecurityError("Invalid metadata field");
            }
        }

        return Object.freeze({
            name: payload.name.trim(),
            email: payload.email.toLowerCase(),
            amount: payload.amount,
            metadata: Object.freeze({ ...metadata })
        });
    }
}

// ------------------------------------------------------
// Idempotency manager
// ------------------------------------------------------

class IdempotencyManager {
    #operations = new Map();

    async execute(key, payload, operation) {
        const fingerprint = crypto
            .createHash("sha256")
            .update(JSON.stringify(payload))
            .digest("hex");

        const existing = this.#operations.get(key);

        if (existing) {
            if (existing.fingerprint !== fingerprint) {
                throw new SecurityError(
                    "Idempotency key conflicts with previous payload",
                    409
                );
            }

            return existing.promise;
        }

        if (this.#operations.size >= CONFIG.maxIdempotencyEntries) {
            throw new SecurityError("Idempotency store is full", 503);
        }

        // Store the promise before awaiting it to prevent concurrent duplicates.
        const promise = Promise.resolve().then(() => operation(payload));

        this.#operations.set(key, {
            fingerprint,
            promise
        });

        try {
            return await promise;
        } catch (error) {
            this.#operations.delete(key);
            throw error;
        }
    }
}

// ------------------------------------------------------
// Security event bus
// ------------------------------------------------------

class SecurityEventBus extends EventEmitter {
    publish(type, details) {
        this.emit("security-event", Object.freeze({
            type,
            timestamp: new Date().toISOString(),
            details
        }));
    }
}

// ------------------------------------------------------
// Security engine
// ------------------------------------------------------

class APISecurityEngine {
    constructor() {
        this.vault = new SecretVault();
        this.limiter = new SlidingWindowLimiter(
            CONFIG.requestLimit,
            CONFIG.windowMs
        );
        this.replay = new ReplayGuard();
        this.abuse = new AbuseDetector();
        this.idempotency = new IdempotencyManager();
        this.events = new SecurityEventBus();
        this.inFlight = 0;

        this.events.on("security-event", event => {
            process.stdout.write(JSON.stringify(event) + "\n");
        });
    }

    reject(statusCode, message, code) {
        throw new SecurityError(message, statusCode, code);
    }

    async authenticate(request) {
        const principal = this.vault.get(request.clientId);

        if (!principal || !principal.active) {
            this.abuse.failure(request.clientId);
            this.reject(401, "Invalid credentials", "AUTH_FAILED");
        }

        if (
            Math.abs(Date.now() - request.timestamp) >
            CONFIG.timestampToleranceMs
        ) {
            this.abuse.failure(request.clientId);
            this.reject(401, "Expired request", "TIMESTAMP_EXPIRED");
        }

        if (!/^[A-Za-z0-9_-]{16,64}$/.test(request.nonce)) {
            this.reject(400, "Invalid nonce", "INVALID_NONCE");
        }

        if (!/^[a-fA-F0-9]{64}$/.test(request.signature)) {
            this.reject(401, "Invalid signature", "INVALID_SIGNATURE");
        }

        if (!RequestSigner.verify(request, principal.secret)) {
            this.abuse.failure(request.clientId);
            this.reject(401, "Invalid signature", "INVALID_SIGNATURE");
        }

        if (!this.replay.accept(
            request.clientId,
            request.nonce,
            Date.now() + CONFIG.timestampToleranceMs
        )) {
            this.abuse.failure(request.clientId);
            this.reject(409, "Request replay detected", "REPLAY");
        }

        return principal;
    }

    async process(request) {
        const identity = request.clientId;
        const ipIdentity = `ip:${request.clientIp}`;

        if (
            this.abuse.isBlocked(identity) ||
            this.abuse.isBlocked(ipIdentity)
        ) {
            this.reject(403, "Abuse protection activated", "BLOCKED");
        }

        const clientRate = this.limiter.consume(identity);
        const ipRate = this.limiter.consume(ipIdentity);

        if (!clientRate.allowed || !ipRate.allowed) {
            this.events.publish("rate_limit", { identity });
            this.reject(429, "Rate limit exceeded", "RATE_LIMIT");
        }

        if (this.inFlight >= CONFIG.maxRequestsInFlight) {
            this.reject(503, "Server capacity reached", "OVERLOADED");
        }

        this.inFlight++;

        try {
            const principal = await this.authenticate(request);

            if (!principal.scopes.has("payments:create")) {
                this.reject(403, "Insufficient scope", "FORBIDDEN");
            }

            if (
                request.method !== "POST" ||
                request.path !== "/api/v1/payments"
            ) {
                this.reject(404, "Endpoint not found", "NOT_FOUND");
            }

            const payload = RequestValidator.validate(
                request.payload
            );

            const result = request.idempotencyKey
                ? await this.idempotency.execute(
                    `${identity}:${request.idempotencyKey}`,
                    payload,
                    data => this.createPayment(data)
                )
                : await this.createPayment(payload);

            this.abuse.success(identity);

            this.events.publish("request_accepted", {
                identity,
                paymentId: result.paymentId
            });

            return {
                statusCode: 200,
                body: result
            };
        } finally {
            this.inFlight--;
        }
    }

    async createPayment(payload) {
        return {
            paymentId: `pay_${crypto.randomUUID()}`,
            amount: payload.amount,
            currency: "INR",
            status: "accepted",
            createdAt: new Date().toISOString()
        };
    }
}

// ------------------------------------------------------
// HTTP request handling
// ------------------------------------------------------

function readBody(req) {
    return new Promise((resolve, reject) => {
        const chunks = [];
        let size = 0;

        req.on("data", chunk => {
            size += chunk.length;

            if (size > CONFIG.maxBodyBytes) {
                reject(new SecurityError("Request body too large", 413));
                req.destroy();
                return;
            }

            chunks.push(chunk);
        });

        req.on("end", () => resolve(Buffer.concat(chunks)));
        req.on("error", reject);
    });
}

function sendJson(res, statusCode, body, headers = {}) {
    res.writeHead(statusCode, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        ...headers
    });

    res.end(JSON.stringify(body));
}

function createServer(engine) {
    return http.createServer(async (req, res) => {
        try {
            if (req.url !== "/api/v1/payments" || req.method !== "POST") {
                sendJson(res, 404, { error: "Not found" });
                return;
            }

            if (req.headers["content-type"] !== "application/json") {
                throw new SecurityError("JSON content type required", 415);
            }

            const body = await readBody(req);

            let payload;

            try {
                payload = JSON.parse(body.toString("utf8"));
            } catch {
                throw new SecurityError("Malformed JSON", 400);
            }

            const request = {
                clientId: req.headers["x-api-client"],
                timestamp: Number(req.headers["x-api-timestamp"]),
                nonce: req.headers["x-api-nonce"],
                signature: req.headers["x-api-signature"],
                idempotencyKey: req.headers["idempotency-key"],
                method: req.method,
                path: req.url,
                clientIp: req.socket.remoteAddress || "unknown",
                body,
                payload
            };

            if (
                typeof request.clientId !== "string" ||
                !Number.isSafeInteger(request.timestamp) ||
                typeof request.nonce !== "string" ||
                typeof request.signature !== "string"
            ) {
                throw new SecurityError("Missing authentication headers", 401);
            }

            const result = await engine.process(request);

            sendJson(res, result.statusCode, result.body, {
                "X-RateLimit-Remaining": String(
                    engine.limiter.consume(request.clientId).remaining ?? 0
                )
            });

        } catch (error) {
            const status = error instanceof SecurityError
                ? error.statusCode
                : 500;

            sendJson(res, status, {
                error: error instanceof SecurityError
                    ? error.code
                    : "INTERNAL_ERROR",
                message: status === 500
                    ? "Internal server error"
                    : error.message
            });
        }
    });
}

// ------------------------------------------------------
// Executable demonstration
// ------------------------------------------------------

async function runDemonstration() {
    const engine = new APISecurityEngine();

    const secret = crypto.randomBytes(32);

    engine.vault.register(
        "enterprise-client",
        secret,
        ["payments:create"]
    );

    const body = Buffer.from(JSON.stringify({
        name: "Enterprise Customer",
        email: "customer@example.com",
        amount: 2500,
        metadata: {
            channel: "enterprise"
        }
    }));

    const request = {
        clientId: "enterprise-client",
        timestamp: Date.now(),
        nonce: crypto.randomBytes(16).toString("hex"),
        method: "POST",
        path: "/api/v1/payments",
        clientIp: "192.0.2.10",
        body,
        payload: JSON.parse(body.toString()),
        idempotencyKey: "enterprise-payment-0001"
    };

    request.signature = RequestSigner.sign(request, secret);

    const first = await engine.process(request);
    const second = await engine.process(request);

    console.log("First response:", first);
    console.log("Idempotent response:", second);

    const limiter = new SlidingWindowLimiter(2, 60_000);

    console.log("Rate test:", [
        limiter.consume("test-client", 1000),
        limiter.consume("test-client", 2000),
        limiter.consume("test-client", 3000)
    ]);
}

async function main() {
    if (process.argv.includes("--server")) {
        const engine = new APISecurityEngine();

        const secret = process.env.API_CLIENT_SECRET;

        if (!secret || Buffer.byteLength(secret) < 32) {
            throw new Error(
                "Set API_CLIENT_SECRET to a secure secret of at least 32 bytes"
            );
        }

        engine.vault.register(
            "enterprise-client",
            Buffer.from(secret),
            ["payments:create"]
        );

        const server = createServer(engine);

        server.listen(CONFIG.port, "127.0.0.1", () => {
            console.log(`API server listening on port ${CONFIG.port}`);
        });

        return;
    }

    await runDemonstration();
}

main().catch(error => {
    console.error("Execution failed:", error.message);
    process.exitCode = 1;
});
