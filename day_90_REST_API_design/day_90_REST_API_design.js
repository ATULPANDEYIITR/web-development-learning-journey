"use strict";

/*
 * REST API Design
 * Node.js implementation using the built-in HTTP module.
 *
 * Run: node rest_api.js
 * Test: node rest_api.js --test
 */

const http = require("node:http");
const { URL } = require("node:url");
const { randomUUID } = require("node:crypto");

// --------------------------------------------------
// HTTP STATUS CODES
// --------------------------------------------------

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
    INTERNAL_ERROR: 500
});

class APIError extends Error {
    constructor(status, message, details = null) {
        super(message);
        this.status = status;
        this.details = details;
    }
}

// --------------------------------------------------
// VALIDATION
// --------------------------------------------------

function validateProduct(input, partial = false) {
    if (
        input === null ||
        typeof input !== "object" ||
        Array.isArray(input)
    ) {
        throw new APIError(
            HTTP.BAD_REQUEST,
            "Body must be a JSON object."
        );
    }

    const allowed = new Set([
        "name",
        "category",
        "price",
        "stock"
    ]);

    const required = [
        "name",
        "category",
        "price",
        "stock"
    ];

    const unknown = Object.keys(input).filter(
        key => !allowed.has(key)
    );

    if (unknown.length) {
        throw new APIError(
            HTTP.BAD_REQUEST,
            "Unknown properties.",
            unknown
        );
    }

    if (!partial) {
        const missing = required.filter(
            key => !Object.hasOwn(input, key)
        );

        if (missing.length) {
            throw new APIError(
                HTTP.UNPROCESSABLE,
                "Missing required properties.",
                missing
            );
        }
    }

    if (partial && Object.keys(input).length === 0) {
        throw new APIError(
            HTTP.BAD_REQUEST,
            "PATCH requires at least one property."
        );
    }

    const result = {};

    if (Object.hasOwn(input, "name")) {
        if (
            typeof input.name !== "string" ||
            !input.name.trim() ||
            input.name.trim().length > 120
        ) {
            throw new APIError(
                HTTP.UNPROCESSABLE,
                "Invalid product name."
            );
        }

        result.name = input.name.trim();
    }

    if (Object.hasOwn(input, "category")) {
        if (
            typeof input.category !== "string" ||
            !input.category.trim()
        ) {
            throw new APIError(
                HTTP.UNPROCESSABLE,
                "Invalid category."
            );
        }

        result.category = input.category.trim();
    }

    if (Object.hasOwn(input, "price")) {
        if (
            typeof input.price !== "number" ||
            !Number.isFinite(input.price) ||
            input.price < 0 ||
            input.price > 10000000
        ) {
            throw new APIError(
                HTTP.UNPROCESSABLE,
                "Price must be a valid non-negative number."
            );
        }

        result.price = Math.round(input.price * 100) / 100;
    }

    if (Object.hasOwn(input, "stock")) {
        if (
            !Number.isSafeInteger(input.stock) ||
            input.stock < 0
        ) {
            throw new APIError(
                HTTP.UNPROCESSABLE,
                "Stock must be a non-negative safe integer."
            );
        }

        result.stock = input.stock;
    }

    return result;
}

// --------------------------------------------------
// RESOURCE STORE
// --------------------------------------------------

class ProductStore {
    #records = new Map();
    #nextId = 1;

    create(data) {
        const product = Object.freeze({
            id: this.#nextId++,
            ...data,
            createdAt: new Date().toISOString(),
            updatedAt: new Date().toISOString()
        });

        this.#records.set(product.id, product);

        return product;
    }

    get(id) {
        const product = this.#records.get(id);

        if (!product) {
            throw new APIError(
                HTTP.NOT_FOUND,
                "Product does not exist."
            );
        }

        return product;
    }

    update(id, data, replace = false) {
        const current = this.get(id);

        const merged = replace
            ? data
            : {
                name: current.name,
                category: current.category,
                price: current.price,
                stock: current.stock,
                ...data
            };

        const validated = validateProduct(merged);

        const updated = Object.freeze({
            id: current.id,
            ...validated,
            createdAt: current.createdAt,
            updatedAt: new Date().toISOString()
        });

        this.#records.set(id, updated);

        return updated;
    }

    delete(id) {
        this.get(id);
        this.#records.delete(id);
    }

    list(query) {
        const page = this.#integer(
            query.get("page"),
            1,
            "page"
        );

        const limit = this.#integer(
            query.get("limit"),
            10,
            "limit"
        );

        if (page < 1 || limit < 1 || limit > 100) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                "Invalid pagination parameters."
            );
        }

        const sortBy = query.get("sort_by") || "id";
        const order = query.get("order") || "asc";

        const sortable = new Set([
            "id",
            "name",
            "category",
            "price",
            "stock",
            "createdAt"
        ]);

        if (!sortable.has(sortBy)) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                "Unsupported sort field."
            );
        }

        if (!["asc", "desc"].includes(order)) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                "Invalid sort order."
            );
        }

        const minPrice = this.#optionalNumber(
            query.get("min_price"),
            "min_price"
        );

        const maxPrice = this.#optionalNumber(
            query.get("max_price"),
            "max_price"
        );

        if (
            minPrice !== null &&
            maxPrice !== null &&
            minPrice > maxPrice
        ) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                "Invalid price range."
            );
        }

        const category = query.get("category");

        let records = Array.from(this.#records.values());

        if (category) {
            records = records.filter(
                p => p.category.toLowerCase() ===
                    category.toLowerCase()
            );
        }

        if (minPrice !== null) {
            records = records.filter(
                p => p.price >= minPrice
            );
        }

        if (maxPrice !== null) {
            records = records.filter(
                p => p.price <= maxPrice
            );
        }

        records.sort((a, b) => {
            const left = a[sortBy];
            const right = b[sortBy];

            let comparison;

            if (typeof left === "string") {
                comparison = left.localeCompare(right);
            } else {
                comparison = left - right;
            }

            if (comparison === 0) {
                comparison = a.id - b.id;
            }

            return order === "asc"
                ? comparison
                : -comparison;
        });

        const total = records.length;
        const offset = (page - 1) * limit;

        return {
            data: records.slice(offset, offset + limit),
            pagination: {
                page,
                limit,
                total,
                totalPages: Math.ceil(total / limit),
                hasNext: offset + limit < total,
                hasPrevious: page > 1
            }
        };
    }

    #integer(value, fallback, field) {
        if (value === null) return fallback;

        if (!/^[1-9]\d*$/.test(value)) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                `Invalid ${field}.`
            );
        }

        const number = Number(value);

        if (!Number.isSafeInteger(number)) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                `${field} exceeds the supported range.`
            );
        }

        return number;
    }

    #optionalNumber(value, field) {
        if (value === null) return null;

        const number = Number(value);

        if (
            value.trim() === "" ||
            !Number.isFinite(number) ||
            number < 0
        ) {
            throw new APIError(
                HTTP.BAD_REQUEST,
                `Invalid ${field}.`
            );
        }

        return number;
    }
}

// --------------------------------------------------
// ROUTER
// --------------------------------------------------

class Router {
    #routes = [];

    register(method, pattern, handler) {
        this.#routes.push({
            method,
            pattern,
            handler
        });
    }

    dispatch(method, pathname, query, body) {
        const path = pathname.replace(/\/+$/, "") || "/";

        for (const route of this.#routes) {
            const match = path.match(route.pattern);

            if (
                match &&
                route.method === method
            ) {
                return route.handler({
                    params: match.slice(1),
                    query,
                    body
                });
            }
        }

        if (
            this.#routes.some(route =>
                route.pattern.test(path)
            )
        ) {
            throw new APIError(
                HTTP.METHOD_NOT_ALLOWED,
                "HTTP method not allowed."
            );
        }

        throw new APIError(
            HTTP.NOT_FOUND,
            "Resource not found."
        );
    }
}

// --------------------------------------------------
// APPLICATION
// --------------------------------------------------

class RESTApplication {
    constructor() {
        this.store = new ProductStore();
        this.router = new Router();

        this.#registerRoutes();
    }

    #registerRoutes() {
        const collection = /^\/api\/v1\/products$/;
        const individual = /^\/api\/v1\/products\/([1-9]\d*)$/;

        this.router.register(
            "GET",
            collection,
            ({ query }) => ({
                status: HTTP.OK,
                body: this.store.list(query)
            })
        );

        this.router.register(
            "POST",
            collection,
            ({ body }) => ({
                status: HTTP.CREATED,
                body: this.store.create(
                    validateProduct(body)
                )
            })
        );

        this.router.register(
            "GET",
            individual,
            ({ params }) => ({
                status: HTTP.OK,
                body: this.store.get(Number(params[0]))
            })
        );

        this.router.register(
            "PUT",
            individual,
            ({ params, body }) => ({
                status: HTTP.OK,
                body: this.store.update(
                    Number(params[0]),
                    body,
                    true
                )
            })
        );

        this.router.register(
            "PATCH",
            individual,
            ({ params, body }) => ({
                status: HTTP.OK,
                body: this.store.update(
                    Number(params[0]),
                    validateProduct(body, true)
                )
            })
        );

        this.router.register(
            "DELETE",
            individual,
            ({ params }) => {
                this.store.delete(Number(params[0]));

                return {
                    status: HTTP.NO_CONTENT,
                    body: null
                };
            }
        );
    }

    async handle(request, response) {
        const requestId = randomUUID();

        response.setHeader("X-Request-ID", requestId);
        response.setHeader("X-Content-Type-Options", "nosniff");
        response.setHeader("Cache-Control", "no-store");

        try {
            const url = new URL(
                request.url,
                `http://${request.headers.host || "localhost"}`
            );

            if (!url.pathname.startsWith("/api/v1/")) {
                throw new APIError(
                    HTTP.NOT_FOUND,
                    "Unsupported API version."
                );
            }

            let body = null;

            if (["POST", "PUT", "PATCH"].includes(request.method)) {
                body = await this.#readJSON(request);
            }

            const result = this.router.dispatch(
                request.method,
                url.pathname,
                url.searchParams,
                body
            );

            response.statusCode = result.status;

            if (result.body === null) {
                response.end();
                return;
            }

            response.setHeader(
                "Content-Type",
                "application/json; charset=utf-8"
            );

            response.end(JSON.stringify(result.body));

        } catch (error) {
            const status = error instanceof APIError
                ? error.status
                : HTTP.INTERNAL_ERROR;

            if (status === HTTP.INTERNAL_ERROR) {
                console.error({
                    requestId,
                    message: error.message
                });
            }

            response.statusCode = status;

            response.setHeader(
                "Content-Type",
                "application/problem+json"
            );

            response.end(JSON.stringify({
                type: "about:blank",
                title: error instanceof APIError
                    ? error.message
                    : "Internal server error",
                status,
                requestId,
                ...(error.details
                    ? { details: error.details }
                    : {})
            }));
        }
    }

    #readJSON(request) {
        return new Promise((resolve, reject) => {
            const chunks = [];
            let size = 0;
            const maxSize = 1024 * 1024;

            const contentType = (
                request.headers["content-type"] || ""
            ).split(";")[0].trim().toLowerCase();

            if (contentType !== "application/json") {
                reject(new APIError(
                    HTTP.BAD_REQUEST,
                    "Content-Type must be application/json."
                ));
                request.resume();
                return;
            }

            request.on("data", chunk => {
                size += chunk.length;

                if (size > maxSize) {
                    reject(new APIError(
                        HTTP.BAD_REQUEST,
                        "Request body exceeds 1 MB."
                    ));

                    request.destroy();
                    return;
                }

                chunks.push(chunk);
            });

            request.on("end", () => {
                try {
                    if (size === 0) {
                        throw new APIError(
                            HTTP.BAD_REQUEST,
                            "Request body is required."
                        );
                    }

                    resolve(JSON.parse(
                        Buffer.concat(chunks).toString("utf8")
                    ));

                } catch (error) {
                    reject(
                        error instanceof APIError
                            ? error
                            : new APIError(
                                HTTP.BAD_REQUEST,
                                "Malformed JSON."
                            )
                    );
                }
            });

            request.on("error", reject);
        });
    }
}

// --------------------------------------------------
// SAMPLE DATA
// --------------------------------------------------

function seed(application) {
    const products = [
        ["Laptop Pro", "Electronics", 85000, 12],
        ["Monitor", "Electronics", 22000, 15],
        ["Office Chair", "Furniture", 12000, 8],
        ["Keyboard", "Electronics", 4500, 30],
        ["Desk", "Furniture", 9500, 6]
    ];

    for (const [name, category, price, stock] of products) {
        application.store.create({
            name,
            category,
            price,
            stock
        });
    }
}

// --------------------------------------------------
// TESTS
// --------------------------------------------------

async function runTests() {
    const app = new RESTApplication();

    const assert = require("node:assert/strict");

    const created = app.store.create({
        name: "Test Laptop",
        category: "Electronics",
        price: 50000,
        stock: 5
    });

    assert.equal(created.id, 1);

    assert.equal(
        app.store.get(1).name,
        "Test Laptop"
    );

    const updated = app.store.update(
        1,
        { price: 45000 }
    );

    assert.equal(updated.price, 45000);

    const result = app.store.list(
        new URLSearchParams({
            page: "1",
            limit: "5",
            sort_by: "price",
            order: "desc"
        })
    );

    assert.equal(result.pagination.total, 1);

    assert.throws(
        () => validateProduct({
            name: "Invalid",
            category: "Test",
            price: -1,
            stock: 2
        }),
        APIError
    );

    assert.throws(
        () => app.store.get(999),
        APIError
    );

    app.store.delete(1);

    assert.throws(
        () => app.store.get(1),
        APIError
    );

    console.log("All REST API tests passed.");
}

// --------------------------------------------------
// SERVER ENTRY POINT
// --------------------------------------------------

async function main() {
    if (process.argv.includes("--test")) {
        await runTests();
        return;
    }

    const portArgument = process.argv.indexOf("--port");

    const port = portArgument >= 0
        ? Number(process.argv[portArgument + 1])
        : 8000;

    if (
        !Number.isInteger(port) ||
        port < 1024 ||
        port > 65535
    ) {
        throw new Error("Invalid server port.");
    }

    const application = new RESTApplication();

    seed(application);

    const server = http.createServer(
        (request, response) => {
            application.handle(request, response);
        }
    );

    server.listen(port, "127.0.0.1", () => {
        console.log(
            `REST API listening at http://127.0.0.1:${port}`
        );
    });

    server.on("error", error => {
        console.error("Server failure:", error.message);
        process.exitCode = 1;
    });
}

main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
