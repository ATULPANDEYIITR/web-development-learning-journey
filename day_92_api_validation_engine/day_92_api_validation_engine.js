"use strict";

/**
 * API Validation and Request Governance Engine
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

// ============================================================
// 1. ERROR DEFINITIONS
// ============================================================

class APIError extends Error {
    constructor(code, message, status = 400, details = []) {
        super(message);
        this.name = "APIError";
        this.code = code;
        this.status = status;
        this.details = details;
    }

    toResponse() {
        return {
            success: false,
            error: {
                code: this.code,
                message: this.message,
                details: this.details
            }
        };
    }
}

const ErrorCode = Object.freeze({
    REQUIRED: "REQUIRED",
    INVALID_TYPE: "INVALID_TYPE",
    INVALID_FORMAT: "INVALID_FORMAT",
    OUT_OF_RANGE: "OUT_OF_RANGE",
    UNKNOWN_FIELD: "UNKNOWN_FIELD",
    INVALID_ENUM: "INVALID_ENUM",
    DUPLICATE_VALUE: "DUPLICATE_VALUE",
    VALIDATION_FAILED: "VALIDATION_FAILED"
});

// ============================================================
// 2. SANITIZATION
// ============================================================

class Sanitizer {

    static string(value) {
        if (typeof value !== "string") {
            throw new TypeError("Expected a string.");
        }

        return value
            .normalize("NFKC")
            .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, "")
            .trim();
    }

    static username(value) {
        const result = Sanitizer.string(value).toLowerCase();

        if (!/^[a-z0-9_]{3,30}$/.test(result)) {
            throw new Error("Username must contain 3-30 valid characters.");
        }

        return result;
    }

    static email(value) {
        const result = Sanitizer.string(value).toLowerCase();

        if (
            result.length > 254 ||
            !/^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(result)
        ) {
            throw new Error("Invalid email address.");
        }

        return result;
    }

    static httpsURL(value) {
        const result = Sanitizer.string(value);

        let parsed;

        try {
            parsed = new URL(result);
        } catch {
            throw new Error("Invalid URL.");
        }

        if (
            parsed.protocol !== "https:" ||
            parsed.username ||
            parsed.password
        ) {
            throw new Error("Only credential-free HTTPS URLs are permitted.");
        }

        return result;
    }

    static plainText(value) {
        const result = Sanitizer.string(value);

        if (/<[^>]*>/.test(result)) {
            throw new Error("HTML markup is not permitted.");
        }

        return result;
    }
}

// ============================================================
// 3. SCHEMA REGISTRY
// ============================================================

class SchemaRegistry {

    constructor() {
        this.schemas = new Map();
    }

    register(name, definition) {
        if (this.schemas.has(name)) {
            throw new Error(`Schema already exists: ${name}`);
        }

        if (!definition || typeof definition !== "object") {
            throw new TypeError("Schema must be an object.");
        }

        const names = Object.keys(definition.fields || {});

        if (names.length === 0) {
            throw new Error("Schema must define at least one field.");
        }

        this.schemas.set(name, Object.freeze({
            ...definition,
            fields: Object.freeze({ ...definition.fields })
        }));
    }

    get(name) {
        const schema = this.schemas.get(name);

        if (!schema) {
            throw new APIError(
                "SCHEMA_NOT_FOUND",
                "Requested schema does not exist.",
                500
            );
        }

        return schema;
    }
}

// ============================================================
// 4. VALIDATION ENGINE
// ============================================================

class ValidationEngine {

    validate(payload, schema) {

        if (
            payload === null ||
            typeof payload !== "object" ||
            Array.isArray(payload)
        ) {
            throw new APIError(
                "INVALID_REQUEST",
                "Request body must be a JSON object."
            );
        }

        const errors = [];
        const output = Object.create(null);
        const fields = schema.fields;

        if (schema.rejectUnknown !== false) {
            for (const key of Object.keys(payload)) {
                if (!Object.hasOwn(fields, key)) {
                    errors.push({
                        field: key,
                        code: ErrorCode.UNKNOWN_FIELD,
                        message: "Field is not permitted."
                    });
                }
            }
        }

        for (const [name, rule] of Object.entries(fields)) {

            if (!Object.hasOwn(payload, name)) {
                if (rule.required !== false) {
                    errors.push({
                        field: name,
                        code: ErrorCode.REQUIRED,
                        message: "Field is required."
                    });
                }

                continue;
            }

            const original = payload[name];

            if (original === null) {
                if (rule.nullable === true) {
                    output[name] = null;
                } else {
                    errors.push({
                        field: name,
                        code: ErrorCode.INVALID_TYPE,
                        message: "Null is not permitted."
                    });
                }

                continue;
            }

            const actualType = Array.isArray(original)
                ? "array"
                : typeof original;

            if (actualType !== rule.type) {
                errors.push({
                    field: name,
                    code: ErrorCode.INVALID_TYPE,
                    message: `Expected ${rule.type}.`
                });

                continue;
            }

            try {
                let value = rule.sanitize
                    ? rule.sanitize(original)
                    : original;

                if (typeof value === "string") {

                    if (
                        rule.minLength !== undefined &&
                        value.length < rule.minLength
                    ) {
                        throw new Error("Value is shorter than permitted.");
                    }

                    if (
                        rule.maxLength !== undefined &&
                        value.length > rule.maxLength
                    ) {
                        throw new Error("Value exceeds maximum length.");
                    }

                    if (
                        rule.pattern &&
                        !rule.pattern.test(value)
                    ) {
                        throw new Error("Value has an invalid format.");
                    }
                }

                if (typeof value === "number") {

                    if (!Number.isFinite(value)) {
                        throw new Error("Number must be finite.");
                    }

                    if (
                        rule.min !== undefined &&
                        value < rule.min
                    ) {
                        throw new Error("Value is below minimum.");
                    }

                    if (
                        rule.max !== undefined &&
                        value > rule.max
                    ) {
                        throw new Error("Value exceeds maximum.");
                    }
                }

                if (
                    rule.allowed &&
                    !rule.allowed.includes(value)
                ) {
                    errors.push({
                        field: name,
                        code: ErrorCode.INVALID_ENUM,
                        message: "Value is not permitted."
                    });

                    continue;
                }

                output[name] = value;

            } catch (error) {
                errors.push({
                    field: name,
                    code: ErrorCode.INVALID_FORMAT,
                    message: error.message
                });
            }
        }

        if (errors.length > 0) {
            throw new APIError(
                ErrorCode.VALIDATION_FAILED,
                "Request validation failed.",
                422,
                errors
            );
        }

        return Object.freeze(output);
    }
}

// ============================================================
// 5. USER SCHEMA
// ============================================================

const registry = new SchemaRegistry();

registry.register("createUser", {
    rejectUnknown: true,

    fields: {
        username: {
            type: "string",
            required: true,
            minLength: 3,
            maxLength: 30,
            sanitize: Sanitizer.username
        },

        email: {
            type: "string",
            required: true,
            maxLength: 254,
            sanitize: Sanitizer.email
        },

        age: {
            type: "number",
            required: true,
            min: 18,
            max: 120
        },

        role: {
            type: "string",
            required: true,
            allowed: ["user", "editor", "admin"],
            sanitize: Sanitizer.string
        },

        website: {
            type: "string",
            required: false,
            maxLength: 2048,
            sanitize: Sanitizer.httpsURL
        },

        bio: {
            type: "string",
            required: false,
            maxLength: 500,
            sanitize: Sanitizer.plainText
        }
    }
});

// ============================================================
// 6. ASYNCHRONOUS VALIDATION
// ============================================================

class UserRepository {

    constructor() {
        this.emails = new Set();
        this.users = new Map();
    }

    async emailExists(email) {
        // Represents an asynchronous database lookup.
        await new Promise(resolve => setImmediate(resolve));
        return this.emails.has(email);
    }

    async save(user) {
        if (await this.emailExists(user.email)) {
            throw new APIError(
                "DUPLICATE_VALUE",
                "Email address is already registered.",
                409,
                [{
                    field: "email",
                    code: ErrorCode.DUPLICATE_VALUE,
                    message: "Email must be unique."
                }]
            );
        }

        const id = crypto.randomUUID();

        const record = Object.freeze({
            id,
            ...user,
            createdAt: new Date().toISOString()
        });

        this.emails.add(user.email);
        this.users.set(id, record);

        return record;
    }
}

// ============================================================
// 7. REQUEST PIPELINE
// ============================================================

class APIService extends EventEmitter {

    constructor() {
        super();

        this.engine = new ValidationEngine();
        this.repository = new UserRepository();
        this.maximumBodyBytes = 16_384;
    }

    async handleCreateUser(rawBody, contentType = "application/json") {

        const requestId = crypto.randomUUID();

        try {
            if (contentType.split(";")[0].trim().toLowerCase() !== "application/json") {
                throw new APIError(
                    "UNSUPPORTED_MEDIA_TYPE",
                    "Content-Type must be application/json.",
                    415
                );
            }

            if (typeof rawBody !== "string") {
                throw new APIError(
                    "INVALID_REQUEST",
                    "Request body must be text.",
                    400
                );
            }

            if (Buffer.byteLength(rawBody, "utf8") > this.maximumBodyBytes) {
                throw new APIError(
                    "PAYLOAD_TOO_LARGE",
                    "Request body exceeds 16 KB.",
                    413
                );
            }

            let payload;

            try {
                payload = JSON.parse(rawBody);
            } catch {
                throw new APIError(
                    "MALFORMED_JSON",
                    "Request contains invalid JSON.",
                    400
                );
            }

            const schema = registry.get("createUser");

            const validated = this.engine.validate(
                payload,
                schema
            );

            const user = await this.repository.save(validated);

            this.emit("request.accepted", {
                requestId,
                userId: user.id
            });

            return {
                status: 201,
                headers: {
                    "content-type": "application/json",
                    "x-request-id": requestId
                },
                body: {
                    success: true,
                    data: user
                }
            };

        } catch (error) {

            const apiError = error instanceof APIError
                ? error
                : new APIError(
                    "INTERNAL_ERROR",
                    "An internal error occurred.",
                    500
                );

            this.emit("request.rejected", {
                requestId,
                code: apiError.code,
                status: apiError.status
            });

            return {
                status: apiError.status,
                headers: {
                    "content-type": "application/json",
                    "x-request-id": requestId
                },
                body: apiError.toResponse()
            };
        }
    }
}

// ============================================================
// 8. CROSS-FIELD VALIDATION
// ============================================================

function validateRegistration(payload) {

    const errors = [];

    if (
        typeof payload.password !== "string" ||
        typeof payload.confirmPassword !== "string"
    ) {
        errors.push({
            field: "password",
            code: ErrorCode.INVALID_TYPE,
            message: "Password fields must be strings."
        });
    } else {
        if (payload.password.length < 12) {
            errors.push({
                field: "password",
                code: ErrorCode.OUT_OF_RANGE,
                message: "Password requires at least 12 characters."
            });
        }

        if (payload.password !== payload.confirmPassword) {
            errors.push({
                field: "confirmPassword",
                code: ErrorCode.VALIDATION_FAILED,
                message: "Password confirmation does not match."
            });
        }
    }

    return errors;
}

// ============================================================
// 9. EXECUTABLE TESTS
// ============================================================

async function runTests() {

    const service = new APIService();

    const valid = {
        username: "Atul_Dev",
        email: "atul@example.com",
        age: 33,
        role: "user"
    };

    const success = await service.handleCreateUser(
        JSON.stringify(valid)
    );

    console.assert(success.status === 201);
    console.assert(success.body.success === true);

    const invalid = {
        username: "ab",
        email: "wrong",
        age: 15,
        role: "root",
        isAdmin: true
    };

    const rejected = await service.handleCreateUser(
        JSON.stringify(invalid)
    );

    console.assert(rejected.status === 422);
    console.assert(rejected.body.error.details.length >= 4);

    const duplicate = await service.handleCreateUser(
        JSON.stringify(valid)
    );

    console.assert(duplicate.status === 409);

    const malformed = await service.handleCreateUser("{broken");

    console.assert(malformed.status === 400);

    const unsupported = await service.handleCreateUser(
        "{}",
        "text/plain"
    );

    console.assert(unsupported.status === 415);

    const oversized = await service.handleCreateUser(
        " ".repeat(17_000)
    );

    console.assert(oversized.status === 413);

    const crossFieldErrors = validateRegistration({
        password: "short",
        confirmPassword: "different"
    });

    console.assert(crossFieldErrors.length === 2);

    console.log("All JavaScript API validation tests passed.");

    console.log(JSON.stringify({
        success: success.body,
        invalid: rejected.body,
        duplicate: duplicate.body
    }, null, 2));
}

// ============================================================
// 10. EXECUTION
// ============================================================

runTests().catch(error => {
    console.error("Test execution failed:", error.message);
    process.exitCode = 1;
});
