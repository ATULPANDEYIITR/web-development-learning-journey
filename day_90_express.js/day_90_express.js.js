"use strict";

/*
 * Express.js REST API
 *
 * Runtime: Node.js 20+
 * Framework: Express 5
 *
 * Installation:
 * npm install express
 *
 * Execution:
 * node server.js
 *
 * Features:
 * - Express application configuration
 * - Modular routes
 * - Controllers and service layer
 * - Middleware pipeline
 * - Authentication
 * - Request validation
 * - Centralized error handling
 * - Rate limiting
 * - Async route handling
 * - Graceful shutdown
 */

const express = require("express");
const crypto = require("node:crypto");

// -------------------------------------------------------
// Configuration
// -------------------------------------------------------

const PORT = Number(process.env.PORT || 3000);
const NODE_ENV = process.env.NODE_ENV || "development";

if (!Number.isInteger(PORT) || PORT < 1 || PORT > 65535) {
    throw new Error("PORT must be between 1 and 65535");
}

const app = express();

app.disable("x-powered-by");

app.use(express.json({
    limit: "100kb",
    strict: true
}));

// -------------------------------------------------------
// Custom Errors
// -------------------------------------------------------

class AppError extends Error {
    constructor(message, statusCode = 500, code = "INTERNAL_ERROR") {
        super(message);
        this.name = "AppError";
        this.statusCode = statusCode;
        this.code = code;
        this.isOperational = true;
    }
}

class ValidationError extends AppError {
    constructor(message) {
        super(message, 400, "VALIDATION_ERROR");
    }
}

class NotFoundError extends AppError {
    constructor(message = "Resource not found") {
        super(message, 404, "NOT_FOUND");
    }
}

// -------------------------------------------------------
// Repository Layer
// -------------------------------------------------------

class UserRepository {

    constructor() {
        this.users = new Map();
        this.nextId = 1;
    }

    async create(data) {

        const email = data.email.trim().toLowerCase();

        for (const user of this.users.values()) {
            if (user.email === email) {
                throw new AppError(
                    "Email already registered",
                    409,
                    "DUPLICATE_EMAIL"
                );
            }
        }

        const user = Object.freeze({
            id: this.nextId++,
            name: data.name.trim(),
            email,
            active: true,
            createdAt: new Date().toISOString()
        });

        this.users.set(user.id, user);

        return user;
    }

    async findById(id) {
        return this.users.get(id) || null;
    }

    async findAll() {
        return Array.from(this.users.values());
    }

    async delete(id) {
        return this.users.delete(id);
    }
}

// -------------------------------------------------------
// Service Layer
// -------------------------------------------------------

class UserService {

    constructor(repository) {
        this.repository = repository;
    }

    validateCreate(data) {

        if (!data || typeof data !== "object" || Array.isArray(data)) {
            throw new ValidationError("Request body must be an object");
        }

        const { name, email } = data;

        if (typeof name !== "string" || !name.trim()) {
            throw new ValidationError("Name is required");
        }

        if (name.trim().length > 100) {
            throw new ValidationError("Name is too long");
        }

        if (typeof email !== "string" || email.length > 254) {
            throw new ValidationError("Valid email is required");
        }

        const normalized = email.trim();

        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(normalized)) {
            throw new ValidationError("Invalid email format");
        }

        return { name, email };
    }

    async create(data) {
        const validated = this.validateCreate(data);
        return this.repository.create(validated);
    }

    async get(id) {

        const user = await this.repository.findById(id);

        if (!user) {
            throw new NotFoundError("User does not exist");
        }

        return user;
    }

    async list() {
        return this.repository.findAll();
    }

    async remove(id) {

        const deleted = await this.repository.delete(id);

        if (!deleted) {
            throw new NotFoundError("User does not exist");
        }
    }
}

// -------------------------------------------------------
// Middleware: Request Identification
// -------------------------------------------------------

function requestIdMiddleware(req, res, next) {

    req.requestId = crypto.randomUUID();

    res.setHeader("X-Request-ID", req.requestId);

    next();
}

// -------------------------------------------------------
// Middleware: Security Headers
// -------------------------------------------------------

function securityMiddleware(req, res, next) {

    res.set({
        "X-Content-Type-Options": "nosniff",
        "X-Frame-Options": "DENY",
        "Referrer-Policy": "no-referrer",
        "Cache-Control": "no-store"
    });

    next();
}

// -------------------------------------------------------
// Middleware: Request Logging
// -------------------------------------------------------

function loggingMiddleware(req, res, next) {

    const started = process.hrtime.bigint();

    res.on("finish", () => {

        const duration = Number(
            process.hrtime.bigint() - started
        ) / 1e6;

        console.log(JSON.stringify({
            requestId: req.requestId,
            method: req.method,
            path: req.path,
            status: res.statusCode,
            durationMs: Number(duration.toFixed(2))
        }));
    });

    next();
}

// -------------------------------------------------------
// Middleware: Rate Limiting
// -------------------------------------------------------

function createRateLimiter(options = {}) {

    const windowMs = options.windowMs || 60000;
    const maxRequests = options.maxRequests || 60;

    const clients = new Map();

    return function rateLimit(req, res, next) {

        // A reverse proxy requires explicit trust configuration.
        // This example uses the direct socket address.
        const key = req.socket.remoteAddress || "unknown";
        const now = Date.now();

        let entry = clients.get(key);

        if (!entry || now >= entry.resetAt) {
            entry = {
                count: 0,
                resetAt: now + windowMs
            };
        }

        entry.count++;

        clients.set(key, entry);

        res.setHeader("RateLimit-Limit", maxRequests);
        res.setHeader(
            "RateLimit-Remaining",
            Math.max(0, maxRequests - entry.count)
        );

        if (entry.count > maxRequests) {
            return next(new AppError(
                "Too many requests",
                429,
                "RATE_LIMIT_EXCEEDED"
            ));
        }

        // Periodically remove expired entries.
        if (clients.size > 10000) {
            for (const [client, record] of clients) {
                if (now >= record.resetAt) {
                    clients.delete(client);
                }
            }
        }

        next();
    };
}

// -------------------------------------------------------
// Middleware: Authentication
// -------------------------------------------------------

function authenticationMiddleware(req, res, next) {

    if (!req.path.startsWith("/admin")) {
        return next();
    }

    const authorization = req.get("Authorization");

    const configuredToken = process.env.ADMIN_TOKEN;

    if (!configuredToken) {
        return next(new AppError(
            "Administrator authentication is not configured",
            503,
            "AUTH_CONFIGURATION_ERROR"
        ));
    }

    const expected = Buffer.from(configuredToken);
    const actual = Buffer.from(
        authorization?.startsWith("Bearer ")
            ? authorization.slice(7)
            : ""
    );

    const valid =
        expected.length === actual.length &&
        crypto.timingSafeEqual(expected, actual);

    if (!valid) {
        return next(new AppError(
            "Invalid authentication credentials",
            401,
            "UNAUTHORIZED"
        ));
    }

    req.user = {
        role: "admin"
    };

    next();
}

// -------------------------------------------------------
// Parameter Validation
// -------------------------------------------------------

function validateId(req, res, next) {

    const id = Number(req.params.id);

    if (!Number.isSafeInteger(id) || id <= 0) {
        return next(new ValidationError(
            "User ID must be a positive integer"
        ));
    }

    req.userId = id;

    next();
}

// -------------------------------------------------------
// Controller Layer
// -------------------------------------------------------

class UserController {

    constructor(service) {
        this.service = service;

        this.create = this.create.bind(this);
        this.get = this.get.bind(this);
        this.list = this.list.bind(this);
        this.remove = this.remove.bind(this);
    }

    async create(req, res) {

        const user = await this.service.create(req.body);

        res.status(201).json({
            success: true,
            data: user
        });
    }

    async get(req, res) {

        const user = await this.service.get(req.userId);

        res.status(200).json({
            success: true,
            data: user
        });
    }

    async list(req, res) {

        const users = await this.service.list();

        res.status(200).json({
            success: true,
            count: users.length,
            data: users
        });
    }

    async remove(req, res) {

        await this.service.remove(req.userId);

        res.status(200).json({
            success: true,
            message: "User deleted"
        });
    }
}

// -------------------------------------------------------
// Application Composition
// -------------------------------------------------------

const repository = new UserRepository();
const service = new UserService(repository);
const controller = new UserController(service);

// Application-level middleware executes in registration order.
app.use(requestIdMiddleware);
app.use(securityMiddleware);
app.use(loggingMiddleware);
app.use(createRateLimiter({
    windowMs: 60000,
    maxRequests: 60
}));

// -------------------------------------------------------
// Health Controller
// -------------------------------------------------------

app.get("/health", (req, res) => {

    res.status(200).json({
        success: true,
        status: "healthy",
        environment: NODE_ENV,
        timestamp: new Date().toISOString()
    });
});

// -------------------------------------------------------
// User Routes
// -------------------------------------------------------

const userRouter = express.Router();

userRouter.get("/", controller.list);

userRouter.post("/", controller.create);

userRouter.get("/:id", validateId, controller.get);

userRouter.delete("/:id", validateId, controller.remove);

app.use("/api/users", userRouter);

// -------------------------------------------------------
// Administrator Routes
// -------------------------------------------------------

const adminRouter = express.Router();

adminRouter.use(authenticationMiddleware);

adminRouter.get("/dashboard", (req, res) => {

    res.json({
        success: true,
        message: "Administrator access granted",
        role: req.user.role
    });
});

app.use("/admin", adminRouter);

// -------------------------------------------------------
// 404 Middleware
// -------------------------------------------------------

app.use((req, res, next) => {

    next(new NotFoundError(
        `Cannot ${req.method} ${req.originalUrl}`
    ));
});

// -------------------------------------------------------
// Centralized Error Middleware
// -------------------------------------------------------

// Express error middleware must use four parameters.
app.use((error, req, res, next) => {

    if (res.headersSent) {
        return next(error);
    }

    const operational = error instanceof AppError;

    const statusCode = operational
        ? error.statusCode
        : 500;

    const code = operational
        ? error.code
        : "INTERNAL_ERROR";

    const message = operational
        ? error.message
        : "Internal server error";

    if (statusCode >= 500) {
        console.error({
            requestId: req.requestId,
            error: error.stack || error.message
        });
    }

    res.status(statusCode).json({
        success: false,
        error: {
            code,
            message
        },
        requestId: req.requestId
    });
});

// -------------------------------------------------------
// Server Lifecycle
// -------------------------------------------------------

let server;

function startServer() {

    server = app.listen(PORT, () => {

        console.log(
            `Express server listening on port ${PORT}`
        );

        console.log(`Environment: ${NODE_ENV}`);
    });

    server.on("error", (error) => {
        console.error("Server startup/runtime error:", error);
        process.exitCode = 1;
    });

    return server;
}

function shutdown(signal) {

    console.log(`${signal} received. Closing server.`);

    if (!server) {
        process.exit(0);
    }

    server.close((error) => {

        if (error) {
            console.error("Shutdown error:", error);
            process.exitCode = 1;
        } else {
            console.log("HTTP server closed.");
        }
    });

    // Prevent indefinite shutdown.
    const timeout = setTimeout(() => {
        console.error("Shutdown timeout.");
        process.exit(1);
    }, 10000);

    timeout.unref();
}

if (require.main === module) {

    startServer();

    process.on("SIGTERM", () => shutdown("SIGTERM"));
    process.on("SIGINT", () => shutdown("SIGINT"));
}

module.exports = {
    app,
    UserRepository,
    UserService,
    AppError
};
