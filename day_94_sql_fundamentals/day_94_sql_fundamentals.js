"use strict";

/*
 * SQL FUNDAMENTALS
 * Event-driven inventory query engine.
 * Demonstrates SELECT, INSERT, UPDATE, DELETE, WHERE,
 * ORDER BY and GROUP BY using Node.js standard-library features.
 *
 * Run: node sql_fundamentals.js
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

class DatabaseError extends Error {
    constructor(message) {
        super(message);
        this.name = "DatabaseError";
    }
}

class ValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "ValidationError";
    }
}

const clone = (value) => structuredClone(value);

class InventoryDatabase extends EventEmitter {
    #products = new Map();
    #categories = new Set();
    #sequence = 1;
    #transactionActive = false;

    constructor() {
        super();
    }

    validateProduct(product) {
        if (!product || typeof product !== "object") {
            throw new ValidationError("A product object is required.");
        }

        if (
            typeof product.name !== "string" ||
            product.name.trim().length === 0
        ) {
            throw new ValidationError("Product name is required.");
        }

        if (!this.#categories.has(product.category)) {
            throw new ValidationError("Unknown product category.");
        }

        if (!Number.isFinite(product.price) || product.price < 0) {
            throw new ValidationError("Price must be non-negative.");
        }

        if (!Number.isInteger(product.stock) || product.stock < 0) {
            throw new ValidationError(
                "Stock must be a non-negative integer."
            );
        }
    }

    insertCategory(name) {
        if (typeof name !== "string" || !name.trim()) {
            throw new ValidationError("Invalid category.");
        }

        if (this.#categories.has(name)) {
            throw new DatabaseError("Category already exists.");
        }

        this.#categories.add(name);
        this.emit("categoryInserted", name);
    }

    // INSERT
    insert(product) {
        this.validateProduct(product);

        const normalized = {
            id: this.#sequence++,
            name: product.name.trim(),
            category: product.category,
            price: Math.round(product.price * 100) / 100,
            stock: product.stock,
            createdAt: new Date().toISOString()
        };

        this.#products.set(normalized.id, normalized);

        this.emit("insert", clone(normalized));
        return clone(normalized);
    }

    // SELECT
    select(predicate = () => true) {
        if (typeof predicate !== "function") {
            throw new ValidationError("Predicate must be a function.");
        }

        return Array.from(this.#products.values())
            .filter(predicate)
            .map(clone);
    }

    // WHERE
    where(filters = {}) {
        const {
            category,
            minimumPrice,
            maximumPrice,
            minimumStock,
            search
        } = filters;

        if (
            minimumPrice !== undefined &&
            (!Number.isFinite(minimumPrice) || minimumPrice < 0)
        ) {
            throw new ValidationError("Invalid minimum price.");
        }

        if (
            maximumPrice !== undefined &&
            (!Number.isFinite(maximumPrice) || maximumPrice < 0)
        ) {
            throw new ValidationError("Invalid maximum price.");
        }

        if (
            minimumPrice !== undefined &&
            maximumPrice !== undefined &&
            minimumPrice > maximumPrice
        ) {
            throw new ValidationError("Invalid price range.");
        }

        if (
            minimumStock !== undefined &&
            (!Number.isInteger(minimumStock) || minimumStock < 0)
        ) {
            throw new ValidationError("Invalid minimum stock.");
        }

        return this.select(product => {
            if (category && product.category !== category) {
                return false;
            }

            if (
                minimumPrice !== undefined &&
                product.price < minimumPrice
            ) {
                return false;
            }

            if (
                maximumPrice !== undefined &&
                product.price > maximumPrice
            ) {
                return false;
            }

            if (
                minimumStock !== undefined &&
                product.stock < minimumStock
            ) {
                return false;
            }

            if (
                search &&
                !product.name.toLowerCase().includes(search.toLowerCase())
            ) {
                return false;
            }

            return true;
        });
    }

    // ORDER BY
    orderBy(records, field, direction = "ASC") {
        const allowedFields = new Set([
            "id",
            "name",
            "category",
            "price",
            "stock"
        ]);

        if (!allowedFields.has(field)) {
            throw new ValidationError("Unsupported sorting field.");
        }

        if (!["ASC", "DESC"].includes(direction)) {
            throw new ValidationError("Invalid sorting direction.");
        }

        const multiplier = direction === "ASC" ? 1 : -1;

        return [...records].sort((a, b) => {
            const left = a[field];
            const right = b[field];

            if (left < right) return -multiplier;
            if (left > right) return multiplier;
            return a.id - b.id;
        });
    }

    // GROUP BY
    groupBy(records, field) {
        const groups = new Map();

        for (const product of records) {
            const key = product[field];

            if (!groups.has(key)) {
                groups.set(key, {
                    category: key,
                    productCount: 0,
                    totalStock: 0,
                    totalValue: 0,
                    prices: []
                });
            }

            const group = groups.get(key);

            group.productCount++;
            group.totalStock += product.stock;
            group.totalValue += product.price * product.stock;
            group.prices.push(product.price);
        }

        return Array.from(groups.values()).map(group => ({
            category: group.category,
            productCount: group.productCount,
            totalStock: group.totalStock,
            totalValue: Number(group.totalValue.toFixed(2)),
            averagePrice: Number(
                (
                    group.prices.reduce((sum, price) => sum + price, 0) /
                    group.productCount
                ).toFixed(2)
            )
        }));
    }

    // UPDATE
    update(id, changes) {
        const existing = this.#products.get(id);

        if (!existing) {
            throw new DatabaseError("Product does not exist.");
        }

        const updated = {
            ...existing,
            ...changes,
            id: existing.id,
            createdAt: existing.createdAt
        };

        this.validateProduct(updated);

        updated.price = Math.round(updated.price * 100) / 100;

        this.#products.set(id, updated);
        this.emit("update", clone(updated));

        return clone(updated);
    }

    // DELETE
    delete(id) {
        const existing = this.#products.get(id);

        if (!existing) {
            throw new DatabaseError("Product does not exist.");
        }

        this.#products.delete(id);
        this.emit("delete", clone(existing));

        return clone(existing);
    }

    /*
     * Atomic in-memory transaction.
     * A snapshot is restored if any operation fails.
     */
    transaction(callback) {
        if (this.#transactionActive) {
            throw new DatabaseError("Nested transactions are not supported.");
        }

        if (typeof callback !== "function") {
            throw new ValidationError("Transaction callback is required.");
        }

        const snapshot = clone(this.#products);
        const previousSequence = this.#sequence;

        this.#transactionActive = true;

        try {
            const result = callback(this);

            if (result instanceof Promise) {
                throw new DatabaseError(
                    "Use transactionAsync for asynchronous operations."
                );
            }

            this.#transactionActive = false;
            this.emit("commit");

            return result;
        } catch (error) {
            this.#products = snapshot;
            this.#sequence = previousSequence;
            this.#transactionActive = false;
            this.emit("rollback", error);

            throw error;
        }
    }

    async transactionAsync(callback) {
        if (this.#transactionActive) {
            throw new DatabaseError("Transaction already active.");
        }

        const snapshot = clone(this.#products);
        const previousSequence = this.#sequence;

        this.#transactionActive = true;

        try {
            const result = await callback(this);
            this.#transactionActive = false;
            this.emit("commit");

            return result;
        } catch (error) {
            this.#products = snapshot;
            this.#sequence = previousSequence;
            this.#transactionActive = false;
            this.emit("rollback", error);

            throw error;
        }
    }
}

async function main() {
    const database = new InventoryDatabase();

    database.on("insert", product => {
        console.log(`[EVENT] INSERT: ${product.name}`);
    });

    database.on("update", product => {
        console.log(`[EVENT] UPDATE: ${product.name}`);
    });

    database.on("delete", product => {
        console.log(`[EVENT] DELETE: ${product.name}`);
    });

    database.on("rollback", () => {
        console.log("[EVENT] TRANSACTION ROLLBACK");
    });

    database.on("commit", () => {
        console.log("[EVENT] TRANSACTION COMMIT");
    });

    for (const category of [
        "Electronics",
        "Furniture",
        "Stationery"
    ]) {
        database.insertCategory(category);
    }

    const sampleProducts = [
        {
            name: "Laptop",
            category: "Electronics",
            price: 65000,
            stock: 12
        },
        {
            name: "Smartphone",
            category: "Electronics",
            price: 35000,
            stock: 25
        },
        {
            name: "Monitor",
            category: "Electronics",
            price: 18000,
            stock: 8
        },
        {
            name: "Office Chair",
            category: "Furniture",
            price: 8500,
            stock: 15
        },
        {
            name: "Office Desk",
            category: "Furniture",
            price: 12000,
            stock: 7
        },
        {
            name: "Notebook",
            category: "Stationery",
            price: 120,
            stock: 100
        },
        {
            name: "Pen",
            category: "Stationery",
            price: 25,
            stock: 0
        }
    ];

    console.log("\n1. INSERT");

    for (const product of sampleProducts) {
        database.insert(product);
    }

    console.log("\n2. SELECT");
    console.table(database.select());

    console.log("\n3. WHERE");
    console.table(database.where({
        minimumPrice: 10000,
        minimumStock: 5
    }));

    console.log("\n4. WHERE WITH TEXT SEARCH");
    console.table(database.where({
        search: "office"
    }));

    console.log("\n5. ORDER BY PRICE ASC");
    console.table(
        database.orderBy(
            database.select(),
            "price",
            "ASC"
        )
    );

    console.log("\n6. ORDER BY STOCK DESC");
    console.table(
        database.orderBy(
            database.select(),
            "stock",
            "DESC"
        )
    );

    console.log("\n7. GROUP BY CATEGORY");
    console.table(
        database.groupBy(
            database.select(),
            "category"
        )
    );

    console.log("\n8. UPDATE");
    database.update(1, {
        stock: 20,
        price: 67000
    });

    console.log("\n9. DELETE");
    database.delete(5);

    console.log("\n10. TRANSACTION WITH FAILURE");

    try {
        database.transaction(db => {
            db.update(2, { stock: 30 });

            db.insert({
                name: "Temporary Product",
                category: "Electronics",
                price: 500,
                stock: 10
            });

            throw new DatabaseError("Simulated transaction failure.");
        });
    } catch (error) {
        console.log("Transaction error:", error.message);
    }

    console.log("Products after rollback:");
    console.table(database.select());

    console.log("\n11. ASYNCHRONOUS TRANSACTION");

    await database.transactionAsync(async db => {
        db.update(3, { stock: 15 });

        await Promise.resolve();

        db.update(4, { stock: 18 });
    });

    console.log("\n12. VALIDATION TEST");

    try {
        database.insert({
            name: "Invalid Product",
            category: "Electronics",
            price: -500,
            stock: 10
        });
    } catch (error) {
        console.log(error.name + ":", error.message);
    }

    console.log("\n13. INVALID SORT FIELD");

    try {
        database.orderBy(database.select(), "password");
    } catch (error) {
        console.log(error.name + ":", error.message);
    }

    console.log("\n14. FINAL INVENTORY");
    console.table(database.select());

    console.log("\nDatabase demonstration completed.");
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
