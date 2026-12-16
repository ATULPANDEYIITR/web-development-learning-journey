"use strict";

/*
 * Backend System Testing Framework
 *
 * Demonstrates:
 * 1. Unit testing
 * 2. Integration testing
 * 3. API testing
 * 4. Database testing
 *
 * Requirements:
 * Node.js 18+
 *
 * Run:
 * node backend_testing.js
 */

const assert = require("node:assert/strict");
const http = require("node:http");
const { DatabaseSync } = require("node:sqlite");

// ============================================================
// APPLICATION SERVICE
// ============================================================

class UserService {
    constructor() {
        this.users = new Map();
        this.nextId = 1;
    }

    createUser(name, email) {
        if (typeof name !== "string" || !name.trim()) {
            throw new Error("Name cannot be empty");
        }

        if (
            typeof email !== "string" ||
            !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())
        ) {
            throw new Error("Invalid email address");
        }

        const normalizedEmail = email.trim().toLowerCase();

        for (const user of this.users.values()) {
            if (user.email === normalizedEmail) {
                throw new Error("Email already exists");
            }
        }

        const user = {
            id: this.nextId++,
            name: name.trim(),
            email: normalizedEmail
        };

        this.users.set(user.id, user);

        return { ...user };
    }

    getUser(id) {
        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new Error("Invalid user ID");
        }

        const user = this.users.get(id);

        return user ? { ...user } : null;
    }

    deleteUser(id) {
        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new Error("Invalid user ID");
        }

        return this.users.delete(id);
    }
}

// ============================================================
// DATABASE REPOSITORY
// ============================================================

class UserRepository {
    constructor(database) {
        this.database = database;

        this.database.exec(`
            CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE
            )
        `);

        this.insertStatement = database.prepare(`
            INSERT INTO users (name, email)
            VALUES (?, ?)
        `);

        this.findStatement = database.prepare(`
            SELECT id, name, email
            FROM users
            WHERE id = ?
        `);

        this.countStatement = database.prepare(`
            SELECT COUNT(*) AS total FROM users
        `);
    }

    create(name, email) {
        const result = this.insertStatement.run(name, email);
        return Number(result.lastInsertRowid);
    }

    findById(id) {
        return this.findStatement.get(id) ?? null;
    }

    count() {
        return this.countStatement.get().total;
    }
}

// ============================================================
// HTTP API
// ============================================================

function createServer(service) {
    return http.createServer((request, response) => {
        response.setHeader("Content-Type", "application/json");
        response.setHeader("Cache-Control", "no-store");
        response.setHeader("X-Content-Type-Options", "nosniff");

        function send(status, data) {
            response.writeHead(status);
            response.end(JSON.stringify(data));
        }

        let pathname;

        try {
            const url = new URL(
                request.url,
                "http://localhost"
            );

            pathname = url.pathname;
        } catch {
            send(400, { error: "Invalid URL" });
            return;
        }

        if (request.method === "POST" && pathname === "/users") {
            let body = "";
            let size = 0;
            let rejected = false;

            request.on("data", chunk => {
                size += chunk.length;

                if (size > 65536) {
                    rejected = true;
                    send(413, { error: "Request too large" });
                    request.destroy();
                    return;
                }

                body += chunk.toString("utf8");
            });

            request.on("end", () => {
                if (rejected) return;

                try {
                    const data = JSON.parse(body);

                    if (
                        data === null ||
                        typeof data !== "object" ||
                        Array.isArray(data)
                    ) {
                        send(400, { error: "JSON object required" });
                        return;
                    }

                    const user = service.createUser(
                        data.name,
                        data.email
                    );

                    send(201, user);

                } catch (error) {
                    send(400, { error: error.message });
                }
            });

            return;
        }

        const match = pathname.match(/^\/users\/(\d+)$/);

        if (request.method === "GET" && match) {
            const id = Number(match[1]);

            try {
                if (!Number.isSafeInteger(id) || id <= 0) {
                    send(400, { error: "Invalid user ID" });
                    return;
                }

                const user = service.getUser(id);

                if (!user) {
                    send(404, { error: "User not found" });
                    return;
                }

                send(200, user);

            } catch (error) {
                send(400, { error: error.message });
            }

            return;
        }

        send(404, { error: "Route not found" });
    });
}

// ============================================================
// TEST UTILITIES
// ============================================================

let passed = 0;
let failed = 0;

function test(name, callback) {
    try {
        callback();
        passed++;
        console.log(`PASS: ${name}`);
    } catch (error) {
        failed++;
        console.error(`FAIL: ${name}`);
        console.error(error.message);
    }
}

async function asyncTest(name, callback) {
    try {
        await callback();
        passed++;
        console.log(`PASS: ${name}`);
    } catch (error) {
        failed++;
        console.error(`FAIL: ${name}`);
        console.error(error.message);
    }
}

// ============================================================
// UNIT TESTS
// ============================================================

function runUnitTests() {
    const service = new UserService();

    test("Create user", () => {
        const user = service.createUser(
            "Atul",
            "atul@example.com"
        );

        assert.equal(user.id, 1);
        assert.equal(user.name, "Atul");
    });

    test("Normalize email", () => {
        const user = service.createUser(
            "User",
            "USER@example.com"
        );

        assert.equal(user.email, "user@example.com");
    });

    test("Reject empty name", () => {
        assert.throws(
            () => service.createUser("", "a@example.com")
        );
    });

    test("Reject invalid email", () => {
        assert.throws(
            () => service.createUser("User", "invalid")
        );
    });

    test("Reject duplicate email", () => {
        service.createUser("A", "duplicate@example.com");

        assert.throws(
            () => service.createUser("B", "DUPLICATE@example.com")
        );
    });

    test("Delete user", () => {
        const user = service.createUser(
            "Delete",
            "delete@example.com"
        );

        assert.equal(service.deleteUser(user.id), true);
        assert.equal(service.getUser(user.id), null);
    });
}

// ============================================================
// DATABASE TESTS
// ============================================================

function runDatabaseTests() {
    const database = new DatabaseSync(":memory:");
    const repository = new UserRepository(database);

    test("Insert database record", () => {
        const id = repository.create(
            "Database User",
            "database@example.com"
        );

        const user = repository.findById(id);

        assert.equal(user.name, "Database User");
    });

    test("Parameterized database lookup", () => {
        const user = repository.findById(1);

        assert.equal(user.email, "database@example.com");
    });

    test("Database unique constraint", () => {
        assert.throws(() => {
            repository.create(
                "Duplicate",
                "database@example.com"
            );
        });
    });

    test("Database count", () => {
        assert.equal(repository.count(), 1);
    });

    database.close();
}

// ============================================================
// INTEGRATION TESTS
// ============================================================

function runIntegrationTests() {
    const service = new UserService();

    test("Complete create and retrieve workflow", () => {
        const user = service.createUser(
            "Integration",
            "integration@example.com"
        );

        const retrieved = service.getUser(user.id);

        assert.deepEqual(retrieved, user);
    });

    test("Complete create and delete workflow", () => {
        const user = service.createUser(
            "Temporary",
            "temporary@example.com"
        );

        assert.equal(service.deleteUser(user.id), true);
        assert.equal(service.getUser(user.id), null);
    });
}

// ============================================================
// API TESTS
// ============================================================

async function runAPITests() {
    const service = new UserService();
    const server = createServer(service);

    await new Promise((resolve, reject) => {
        server.once("error", reject);
        server.listen(0, "127.0.0.1", resolve);
    });

    const address = server.address();
    const baseURL = `http://127.0.0.1:${address.port}`;

    try {
        await asyncTest("POST API creates user", async () => {
            const response = await fetch(`${baseURL}/users`, {
                method: "POST",
                headers: {
                    "Content-Type": "application/json"
                },
                body: JSON.stringify({
                    name: "API User",
                    email: "api@example.com"
                })
            });

            assert.equal(response.status, 201);

            const user = await response.json();
            assert.equal(user.email, "api@example.com");
        });

        await asyncTest("GET API retrieves user", async () => {
            const user = service.createUser(
                "GET User",
                "get@example.com"
            );

            const response = await fetch(
                `${baseURL}/users/${user.id}`
            );

            assert.equal(response.status, 200);

            const result = await response.json();
            assert.equal(result.id, user.id);
        });

        await asyncTest("GET API returns 404", async () => {
            const response = await fetch(
                `${baseURL}/users/99999`
            );

            assert.equal(response.status, 404);
        });

        await asyncTest("POST API rejects invalid input", async () => {
            const response = await fetch(`${baseURL}/users`, {
                method: "POST",
                headers: {
                    "Content-Type": "application/json"
                },
                body: JSON.stringify({
                    name: "",
                    email: "invalid"
                })
            });

            assert.equal(response.status, 400);
        });

    } finally {
        await new Promise((resolve, reject) => {
            server.close(error => {
                if (error) reject(error);
                else resolve();
            });
        });
    }
}

// ============================================================
// EXECUTION
// ============================================================

async function main() {
    console.log("\nUNIT TESTS");
    runUnitTests();

    console.log("\nDATABASE TESTS");
    runDatabaseTests();

    console.log("\nINTEGRATION TESTS");
    runIntegrationTests();

    console.log("\nAPI TESTS");
    await runAPITests();

    console.log("\nTEST RESULTS");
    console.log(`Passed: ${passed}`);
    console.log(`Failed: ${failed}`);
    console.log(`Total: ${passed + failed}`);

    if (failed > 0) {
        process.exitCode = 1;
    }
}

main().catch(error => {
    console.error("Test execution failed:", error);
    process.exitCode = 1;
});
