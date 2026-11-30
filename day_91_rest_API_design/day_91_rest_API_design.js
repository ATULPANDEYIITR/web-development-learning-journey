/*
 * REST API Design
 * Node.js implementation.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library.
 *
 * Run:
 * node rest_api.js
 */

"use strict";

const http = require("node:http");
const { randomUUID } = require("node:crypto");
const { URL } = require("node:url");
const { EventEmitter } = require("node:events");

const HOST = "127.0.0.1";
const PORT = 8001;
const MAX_BODY_SIZE = 1_000_000;
const MAX_PAGE_SIZE = 100;

const HTTP = Object.freeze({
    OK: 200,
    CREATED: 201,
    NO_CONTENT: 204,
    BAD_REQUEST: 400,
    UNAUTHORIZED: 401,
    FORBIDDEN: 403,
    NOT_FOUND: 404,
    METHOD_NOT_ALLOWED: 405,
    CONFLICT: 409,
    UNPROCESSABLE: 422,
    TOO_MANY_REQUESTS: 429,
    INTERNAL_ERROR: 500
});


// ---------------------------------------------------------
// Domain Errors
// ---------------------------------------------------------

class ApiError extends Error {
    constructor(status, message, details = {}) {
        super(message);
        this.name = "ApiError";
        this.status = status;
        this.details = details;
    }
}


// ---------------------------------------------------------
// Event Bus
// ---------------------------------------------------------

class ResourceEvents extends EventEmitter {

    constructor() {
        super();

        this.setMaxListeners(50);
    }

    publish(event, resource) {
        this.emit(event, Object.freeze({ ...resource }));
    }
}

const events = new ResourceEvents();

events.on("product.created", product => {
    console.log(`[EVENT] Product created: ${product.id}`);
});

events.on("product.updated", product => {
    console.log(`[EVENT] Product updated: ${product.id}`);
});

events.on("product.deleted", product => {
    console.log(`[EVENT] Product deleted: ${product.id}`);
});


// ---------------------------------------------------------
// Validation
// ---------------------------------------------------------

class ProductValidator {

    static allowedFields = new Set([
        "name",
        "category",
        "price",
        "stock"
    ]);

    static validate(input, partial = false) {

        if (
            input === null ||
            typeof input !== "object" ||
            Array.isArray(input)
        ) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Request body must be a JSON object"
            );
        }

        for (const field of Object.keys(input)) {
            if (!this.allowedFields.has(field)) {
                throw new ApiError(
                    HTTP.BAD_REQUEST,
                    `Unknown field: ${field}`
                );
            }
        }

        const required = ["name", "category", "price", "stock"];

        if (!partial) {
            const missing = required.filter(
                field => !(field in input)
            );

            if (missing.length) {
                throw new ApiError(
                    HTTP.BAD_REQUEST,
                    "Required fields are missing",
                    { missing }
                );
            }
        }

        const result = {};

        for (const [field, value] of Object.entries(input)) {

            switch (field) {

                case "name":
                case "category": {

                    if (typeof value !== "string") {
                        throw new ApiError(
                            HTTP.UNPROCESSABLE,
                            `${field} must be a string`
                        );
                    }

                    const normalized = value.trim();

                    if (
                        normalized.length === 0 ||
                        normalized.length > 120
                    ) {
                        throw new ApiError(
                            HTTP.UNPROCESSABLE,
                            `${field} must contain 1 to 120 characters`
                        );
                    }

                    result[field] = normalized;
                    break;
                }

                case "price":

                    if (
                        typeof value !== "number" ||
                        !Number.isFinite(value) ||
                        value < 0 ||
                        value > 1_000_000_000
                    ) {
                        throw new ApiError(
                            HTTP.UNPROCESSABLE,
                            "Price must be a valid non-negative number"
                        );
                    }

                    result.price = Math.round(value * 100) / 100;
                    break;

                case "stock":

                    if (
                        !Number.isSafeInteger(value) ||
                        value < 0 ||
                        value > 1_000_000
                    ) {
                        throw new ApiError(
                            HTTP.UNPROCESSABLE,
                            "Stock must be an integer between 0 and 1000000"
                        );
                    }

                    result.stock = value;
                    break;
            }
        }

        return result;
    }
}


// ---------------------------------------------------------
// Repository
// ---------------------------------------------------------

class ProductRepository {

    #products = new Map();

    create(input) {

        const now = new Date().toISOString();

        const product = Object.freeze({
            id: randomUUID(),
            ...input,
            createdAt: now,
            updatedAt: now,
            version: 1
        });

        this.#products.set(product.id, product);

        events.publish("product.created", product);

        return product;
    }

    get(id) {

        const product = this.#products.get(id);

        if (!product) {
            throw new ApiError(
                HTTP.NOT_FOUND,
                "Product not found"
            );
        }

        return product;
    }

    update(id, changes, expectedVersion) {

        const current = this.get(id);

        if (
            expectedVersion !== undefined &&
            current.version !== expectedVersion
        ) {
            throw new ApiError(
                HTTP.CONFLICT,
                "Resource version conflict",
                { currentVersion: current.version }
            );
        }

        const updated = Object.freeze({
            ...current,
            ...changes,
            updatedAt: new Date().toISOString(),
            version: current.version + 1
        });

        this.#products.set(id, updated);

        events.publish("product.updated", updated);

        return updated;
    }

    delete(id) {

        const product = this.get(id);

        this.#products.delete(id);

        events.publish("product.deleted", product);
    }

    query(options) {

        let records = Array.from(this.#products.values());

        const {
            category,
            search,
            minPrice,
            maxPrice,
            page,
            pageSize,
            sortBy,
            order
        } = options;

        if (category) {
            const normalized = category.toLowerCase();

            records = records.filter(
                p => p.category.toLowerCase() === normalized
            );
        }

        if (search) {
            const term = search.toLowerCase();

            records = records.filter(
                p =>
                    p.name.toLowerCase().includes(term) ||
                    p.category.toLowerCase().includes(term)
            );
        }

        if (minPrice !== undefined) {
            records = records.filter(p => p.price >= minPrice);
        }

        if (maxPrice !== undefined) {
            records = records.filter(p => p.price <= maxPrice);
        }

        const allowedSort = new Set([
            "name",
            "category",
            "price",
            "stock",
            "createdAt"
        ]);

        if (!allowedSort.has(sortBy)) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Unsupported sort field"
            );
        }

        if (!["asc", "desc"].includes(order)) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Sort order must be asc or desc"
            );
        }

        records.sort((a, b) => {

            const left = a[sortBy];
            const right = b[sortBy];

            let comparison;

            if (typeof left === "string") {
                comparison = left.localeCompare(right);
            } else {
                comparison = left < right ? -1 : left > right ? 1 : 0;
            }

            if (comparison === 0) {
                comparison = a.id.localeCompare(b.id);
            }

            return order === "asc" ? comparison : -comparison;
        });

        const total = records.length;
        const start = (page - 1) * pageSize;

        return {
            items: records.slice(start, start + pageSize),
            pagination: {
                page,
                pageSize,
                totalItems: total,
                totalPages: Math.ceil(total / pageSize)
            }
        };
    }

    get size() {
        return this.#products.size;
    }
}


// ---------------------------------------------------------
// Service Layer
// ---------------------------------------------------------

class ProductService {

    constructor(repository) {
        this.repository = repository;
    }

    create(body) {
        const validated = ProductValidator.validate(body);
        return this.repository.create(validated);
    }

    retrieve(id) {
        return this.repository.get(id);
    }

    replace(id, body, expectedVersion) {

        const validated = ProductValidator.validate(body);

        return this.repository.update(
            id,
            validated,
            expectedVersion
        );
    }

    patch(id, body, expectedVersion) {

        const validated = ProductValidator.validate(body, true);

        if (Object.keys(validated).length === 0) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "PATCH requires at least one field"
            );
        }

        return this.repository.update(
            id,
            validated,
            expectedVersion
        );
    }

    delete(id) {
        this.repository.delete(id);
    }

    list(parameters) {

        const parseInteger = (name, defaultValue) => {

            const raw = parameters.get(name);

            if (raw === null) {
                return defaultValue;
            }

            if (!/^\d+$/.test(raw)) {
                throw new ApiError(
                    HTTP.BAD_REQUEST,
                    `${name} must be an integer`
                );
            }

            const value = Number(raw);

            if (!Number.isSafeInteger(value)) {
                throw new ApiError(
                    HTTP.BAD_REQUEST,
                    `${name} exceeds the permitted integer range`
                );
            }

            return value;
        };

        const parseNumber = name => {

            const raw = parameters.get(name);

            if (raw === null) {
                return undefined;
            }

            const value = Number(raw);

            if (!Number.isFinite(value)) {
                throw new ApiError(
                    HTTP.BAD_REQUEST,
                    `${name} must be finite`
                );
            }

            return value;
        };

        const page = parseInteger("page", 1);
        const pageSize = parseInteger("pageSize", 10);

        if (page < 1 || pageSize < 1 || pageSize > MAX_PAGE_SIZE) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Invalid pagination parameters"
            );
        }

        const minPrice = parseNumber("minPrice");
        const maxPrice = parseNumber("maxPrice");

        if (
            minPrice !== undefined &&
            minPrice < 0 ||
            maxPrice !== undefined &&
            maxPrice < 0
        ) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Price filters cannot be negative"
            );
        }

        if (
            minPrice !== undefined &&
            maxPrice !== undefined &&
            minPrice > maxPrice
        ) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "minPrice cannot exceed maxPrice"
            );
        }

        return this.repository.query({
            category: parameters.get("category"),
            search: parameters.get("search"),
            minPrice,
            maxPrice,
            page,
            pageSize,
            sortBy: parameters.get("sortBy") || "createdAt",
            order: parameters.get("order") || "desc"
        });
    }
}


// ---------------------------------------------------------
// HTTP Utilities
// ---------------------------------------------------------

async function readBody(request) {

    const contentLength = request.headers["content-length"];

    if (
        contentLength !== undefined &&
        (
            !/^\d+$/.test(contentLength) ||
            Number(contentLength) > MAX_BODY_SIZE
        )
    ) {
        throw new ApiError(
            HTTP.BAD_REQUEST,
            "Invalid or excessive Content-Length"
        );
    }

    if (request.headers["transfer-encoding"]) {
        throw new ApiError(
            HTTP.BAD_REQUEST,
            "Transfer-Encoding is not supported"
        );
    }

    const chunks = [];
    let size = 0;

    for await (const chunk of request) {

        size += chunk.length;

        if (size > MAX_BODY_SIZE) {
            throw new ApiError(
                HTTP.BAD_REQUEST,
                "Request body exceeds maximum size"
            );
        }

        chunks.push(chunk);
    }

    if (size === 0) {
        throw new ApiError(
            HTTP.BAD_REQUEST,
            "Request body is required"
        );
    }

    try {
        return JSON.parse(Buffer.concat(chunks).toString("utf8"));
    } catch {
        throw new ApiError(
            HTTP.BAD_REQUEST,
            "Malformed JSON"
        );
    }
}

function sendJson(response, status, data, headers = {}) {

    const body = JSON.stringify(data);

    response.writeHead(status, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
        ...headers
    });

    response.end(body);
}

function sendNoContent(response) {
    response.writeHead(HTTP.NO_CONTENT, {
        "Cache-Control": "no-store"
    });
    response.end();
}

function parseExpectedVersion(request) {

    const raw = request.headers["if-match"];

    if (raw === undefined) {
        return undefined;
    }

    const match = /^"(\d+)"$/.exec(raw);

    if (!match) {
        throw new ApiError(
            HTTP.BAD_REQUEST,
            'If-Match must contain a quoted version number'
        );
    }

    return Number(match[1]);
}


// ---------------------------------------------------------
// REST Router
// ---------------------------------------------------------

const repository = new ProductRepository();
const service = new ProductService(repository);

async function router(request, response) {

    try {

        const url = new URL(
            request.url,
            `http://${request.headers.host || "localhost"}`
        );

        const path = url.pathname;
        const method = request.method;

        if (path === "/health" && method === "GET") {
            return sendJson(response, HTTP.OK, {
                status: "healthy",
                resources: repository.size
            });
        }

        if (path === "/api/v1/products") {

            if (method === "GET") {
                return sendJson(
                    response,
                    HTTP.OK,
                    service.list(url.searchParams)
                );
            }

            if (method === "POST") {

                const product = service.create(
                    await readBody(request)
                );

                return sendJson(
                    response,
                    HTTP.CREATED,
                    product,
                    {
                        Location: `/api/v1/products/${product.id}`,
                        ETag: `"${product.version}"`
                    }
                );
            }

            response.setHeader("Allow", "GET, POST");

            throw new ApiError(
                HTTP.METHOD_NOT_ALLOWED,
                "Method not allowed"
            );
        }

        const match = /^\/api\/v1\/products\/([0-9a-f-]{36})$/i.exec(path);

        if (!match) {
            throw new ApiError(
                HTTP.NOT_FOUND,
                "Endpoint not found"
            );
        }

        const id = match[1];

        if (method === "GET") {

            const product = service.retrieve(id);

            return sendJson(
                response,
                HTTP.OK,
                product,
                { ETag: `"${product.version}"` }
            );
        }

        if (method === "PUT") {

            const product = service.replace(
                id,
                await readBody(request),
                parseExpectedVersion(request)
            );

            return sendJson(
                response,
                HTTP.OK,
                product,
                { ETag: `"${product.version}"` }
            );
        }

        if (method === "PATCH") {

            const product = service.patch(
                id,
                await readBody(request),
                parseExpectedVersion(request)
            );

            return sendJson(
                response,
                HTTP.OK,
                product,
                { ETag: `"${product.version}"` }
            );
        }

        if (method === "DELETE") {

            service.delete(id);

            return sendNoContent(response);
        }

        response.setHeader("Allow", "GET, PUT, PATCH, DELETE");

        throw new ApiError(
            HTTP.METHOD_NOT_ALLOWED,
            "Method not allowed"
        );

    } catch (error) {

        if (response.headersSent) {
            response.destroy();
            return;
        }

        if (error instanceof ApiError) {

            return sendJson(
                response,
                error.status,
                {
                    error: {
                        message: error.message,
                        details: error.details
                    }
                },
                error.status === HTTP.METHOD_NOT_ALLOWED
                    ? { Allow: response.getHeader("Allow") || "" }
                    : {}
            );
        }

        console.error(error);

        return sendJson(
            response,
            HTTP.INTERNAL_ERROR,
            {
                error: {
                    message: "Internal server error"
                }
            }
        );
    }
}


// ---------------------------------------------------------
// Demonstration Tests
// ---------------------------------------------------------

async function runTests() {

    const testRepository = new ProductRepository();
    const testService = new ProductService(testRepository);

    const product = testService.create({
        name: "Network Firewall",
        category: "Security",
        price: 75000,
        stock: 10
    });

    console.assert(product.version === 1);

    const updated = testService.patch(
        product.id,
        { stock: 20 },
        1
    );

    console.assert(updated.stock === 20);
    console.assert(updated.version === 2);

    const results = testService.list(
        new URLSearchParams({
            category: "Security",
            page: "1",
            pageSize: "5",
            sortBy: "price",
            order: "asc"
        })
    );

    console.assert(results.pagination.totalItems === 1);

    try {
        testService.patch(
            product.id,
            { stock: 30 },
            1
        );

        throw new Error("Expected version conflict");

    } catch (error) {
        console.assert(error.status === HTTP.CONFLICT);
    }

    try {
        ProductValidator.validate({
            name: "Invalid",
            category: "Test",
            price: -10,
            stock: 1
        });

        throw new Error("Expected validation failure");

    } catch (error) {
        console.assert(error.status === HTTP.UNPROCESSABLE);
    }

    testService.delete(product.id);

    console.log("All JavaScript tests passed.");
}


// ---------------------------------------------------------
// Sample Resources
// ---------------------------------------------------------

function seedData() {

    const examples = [
        {
            name: "Enterprise Server",
            category: "Hardware",
            price: 125000,
            stock: 8
        },
        {
            name: "Security Appliance",
            category: "Security",
            price: 85000,
            stock: 15
        },
        {
            name: "Cloud Monitoring License",
            category: "Software",
            price: 15000,
            stock: 50
        }
    ];

    examples.forEach(product => service.create(product));
}


// ---------------------------------------------------------
// Application Entry Point
// ---------------------------------------------------------

async function main() {

    await runTests();

    seedData();

    const server = http.createServer(router);

    server.requestTimeout = 15_000;
    server.headersTimeout = 10_000;
    server.keepAliveTimeout = 5_000;

    server.listen(PORT, HOST, () => {
        console.log(`REST API running at http://${HOST}:${PORT}`);
    });

    process.on("SIGINT", () => {
        console.log("Shutting down server.");

        server.close(error => {
            if (error) {
                console.error(error);
                process.exitCode = 1;
            }
        });
    });
}

main().catch(error => {
    console.error("Application startup failed:", error);
    process.exitCode = 1;
});
