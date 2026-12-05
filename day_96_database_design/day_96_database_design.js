"use strict";

/*
 * DATABASE DESIGN AND TRANSACTION WORKFLOW
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 *
 * Demonstrates:
 * - Relational entity modeling
 * - Primary and foreign key relationships
 * - Normalization
 * - Unique and check constraints
 * - Event-driven transaction processing
 * - Index-aware query planning
 * - Referential integrity
 * - Optimistic concurrency control
 * - Rollback and audit events
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");
const assert = require("node:assert/strict");

class DatabaseError extends Error {}
class ConstraintError extends DatabaseError {}
class TransactionError extends DatabaseError {}
class ConcurrencyError extends DatabaseError {}

const OrderStatus = Object.freeze({
    PENDING: "PENDING",
    CONFIRMED: "CONFIRMED",
    SHIPPED: "SHIPPED",
    CANCELLED: "CANCELLED"
});

const TRANSITIONS = Object.freeze({
    PENDING: ["CONFIRMED", "CANCELLED"],
    CONFIRMED: ["SHIPPED", "CANCELLED"],
    SHIPPED: [],
    CANCELLED: []
});

class RelationalDatabase extends EventEmitter {
    constructor() {
        super();

        this.tables = {
            customers: new Map(),
            categories: new Map(),
            products: new Map(),
            orders: new Map(),
            orderItems: new Map()
        };

        this.indexes = {
            customerEmail: new Map(),
            productCategory: new Map(),
            ordersByCustomer: new Map()
        };

        this.counters = {
            customers: 0,
            categories: 0,
            products: 0,
            orders: 0,
            orderItems: 0
        };

        this.revision = 0;
        this.auditLog = [];
        this.transactionActive = false;
    }

    nextId(table) {
        if (!(table in this.counters)) {
            throw new DatabaseError(`Unknown table: ${table}`);
        }

        return ++this.counters[table];
    }

    recordEvent(type, details) {
        const event = Object.freeze({
            id: randomUUID(),
            type,
            timestamp: new Date().toISOString(),
            revision: this.revision,
            details: structuredClone(details)
        });

        this.auditLog.push(event);
        this.emit(type, event);
    }

    validateText(value, field, maximum = 100) {
        if (
            typeof value !== "string" ||
            value.trim().length === 0 ||
            value.length > maximum
        ) {
            throw new ConstraintError(`Invalid ${field}`);
        }

        return value.trim();
    }

    addCustomer({ name, email }) {
        name = this.validateText(name, "customer name");

        email = this.validateText(email, "email", 254).toLowerCase();

        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
            throw new ConstraintError("Invalid email format");
        }

        if (this.indexes.customerEmail.has(email)) {
            throw new ConstraintError("Email must be unique");
        }

        const id = this.nextId("customers");

        const customer = Object.freeze({
            id,
            name,
            email,
            createdAt: new Date().toISOString()
        });

        this.tables.customers.set(id, customer);
        this.indexes.customerEmail.set(email, id);

        this.revision++;
        this.recordEvent("customer.created", { id, email });

        return id;
    }

    addCategory(name) {
        name = this.validateText(name, "category name");

        const duplicate = [...this.tables.categories.values()]
            .some(category => category.name.toLowerCase() === name.toLowerCase());

        if (duplicate) {
            throw new ConstraintError("Category already exists");
        }

        const id = this.nextId("categories");

        this.tables.categories.set(
            id,
            Object.freeze({ id, name })
        );

        this.revision++;

        return id;
    }

    addProduct({ categoryId, name, price, stock }) {
        if (!this.tables.categories.has(categoryId)) {
            throw new ConstraintError("Category foreign key violation");
        }

        name = this.validateText(name, "product name");

        if (!Number.isSafeInteger(price) || price < 0) {
            throw new ConstraintError(
                "Price must be a non-negative integer in minor currency units"
            );
        }

        if (!Number.isSafeInteger(stock) || stock < 0) {
            throw new ConstraintError("Invalid stock quantity");
        }

        const id = this.nextId("products");

        const product = {
            id,
            categoryId,
            name,
            price,
            stock,
            version: 0
        };

        this.tables.products.set(id, product);

        if (!this.indexes.productCategory.has(categoryId)) {
            this.indexes.productCategory.set(categoryId, new Set());
        }

        this.indexes.productCategory.get(categoryId).add(id);

        this.revision++;

        return id;
    }

    /*
     * Transactions use a private working snapshot.
     * Changes are published only after all operations succeed.
     * A revision check prevents committing over a changed database.
     */
    async transaction(callback) {
        if (this.transactionActive) {
            throw new TransactionError(
                "Nested or concurrent transactions on this instance are unsupported"
            );
        }

        this.transactionActive = true;

        const startingRevision = this.revision;

        const working = structuredClone({
            tables: this.tables,
            indexes: this.indexes,
            counters: this.counters
        });

        const transaction = new TransactionContext(working);

        try {
            const result = await callback(transaction);

            if (this.revision !== startingRevision) {
                throw new ConcurrencyError(
                    "Database changed during transaction"
                );
            }

            transaction.validate();

            this.tables = working.tables;
            this.indexes = working.indexes;
            this.counters = working.counters;

            this.revision++;

            this.recordEvent("transaction.committed", {
                startingRevision,
                operations: transaction.operations.length
            });

            return result;
        } catch (error) {
            this.recordEvent("transaction.rolled_back", {
                reason: error.message
            });

            throw error;
        } finally {
            this.transactionActive = false;
        }
    }

    getCustomerOrders(customerId) {
        const customer = this.tables.customers.get(customerId);

        if (!customer) {
            throw new ConstraintError("Customer does not exist");
        }

        const orderIds = this.indexes.ordersByCustomer.get(customerId);

        return [...(orderIds || [])].map(id => {
            return this.tables.orders.get(id);
        });
    }

    integrityReport() {
        const violations = [];

        for (const product of this.tables.products.values()) {
            if (!this.tables.categories.has(product.categoryId)) {
                violations.push(`Product ${product.id}: invalid category`);
            }

            if (product.stock < 0 || product.price < 0) {
                violations.push(`Product ${product.id}: invalid values`);
            }
        }

        for (const order of this.tables.orders.values()) {
            if (!this.tables.customers.has(order.customerId)) {
                violations.push(`Order ${order.id}: invalid customer`);
            }
        }

        return violations;
    }
}

class TransactionContext {
    constructor(working) {
        this.tables = working.tables;
        this.indexes = working.indexes;
        this.counters = working.counters;
        this.operations = [];
    }

    addOrder(customerId, items) {
        if (!this.tables.customers.has(customerId)) {
            throw new ConstraintError("Customer does not exist");
        }

        if (!Array.isArray(items) || items.length === 0) {
            throw new ConstraintError("Order must contain items");
        }

        const seen = new Set();

        for (const item of items) {
            if (seen.has(item.productId)) {
                throw new ConstraintError("Duplicate product in order");
            }

            seen.add(item.productId);

            if (
                !Number.isSafeInteger(item.quantity) ||
                item.quantity <= 0
            ) {
                throw new ConstraintError("Invalid item quantity");
            }
        }

        const orderId = ++this.counters.orders;

        const order = {
            id: orderId,
            customerId,
            status: OrderStatus.PENDING,
            createdAt: new Date().toISOString(),
            items: [],
            version: 0
        };

        this.tables.orders.set(orderId, order);

        if (!this.indexes.ordersByCustomer.has(customerId)) {
            this.indexes.ordersByCustomer.set(customerId, new Set());
        }

        this.indexes.ordersByCustomer.get(customerId).add(orderId);

        for (const item of items) {
            const product = this.tables.products.get(item.productId);

            if (!product) {
                throw new ConstraintError("Product does not exist");
            }

            if (product.stock < item.quantity) {
                throw new ConstraintError("Insufficient inventory");
            }

            product.stock -= item.quantity;
            product.version++;

            const orderItem = {
                id: ++this.counters.orderItems,
                orderId,
                productId: product.id,
                quantity: item.quantity,
                unitPrice: product.price
            };

            this.tables.orderItems.set(
                orderItem.id,
                orderItem
            );

            order.items.push(orderItem.id);
        }

        this.operations.push({
            type: "ORDER_CREATED",
            orderId
        });

        return orderId;
    }

    updateOrderStatus(orderId, status, expectedVersion) {
        const order = this.tables.orders.get(orderId);

        if (!order) {
            throw new ConstraintError("Order does not exist");
        }

        if (order.version !== expectedVersion) {
            throw new ConcurrencyError("Stale order version");
        }

        if (!Object.values(OrderStatus).includes(status)) {
            throw new ConstraintError("Unknown order status");
        }

        if (!TRANSITIONS[order.status].includes(status)) {
            throw new ConstraintError("Invalid order state transition");
        }

        if (status === OrderStatus.CANCELLED) {
            for (const itemId of order.items) {
                const item = this.tables.orderItems.get(itemId);
                const product = this.tables.products.get(item.productId);

                product.stock += item.quantity;
                product.version++;
            }
        }

        const previous = order.status;

        order.status = status;
        order.version++;

        this.operations.push({
            type: "ORDER_STATUS_CHANGED",
            orderId,
            previous,
            status
        });
    }

    validate() {
        for (const order of this.tables.orders.values()) {
            if (!this.tables.customers.has(order.customerId)) {
                throw new ConstraintError("Broken customer relationship");
            }
        }

        for (const item of this.tables.orderItems.values()) {
            if (
                !this.tables.orders.has(item.orderId) ||
                !this.tables.products.has(item.productId)
            ) {
                throw new ConstraintError("Broken order item relationship");
            }
        }
    }
}

async function main() {
    const database = new RelationalDatabase();

    database.on("transaction.committed", event => {
        console.log("COMMIT EVENT:", event.details);
    });

    database.on("transaction.rolled_back", event => {
        console.log("ROLLBACK EVENT:", event.details.reason);
    });

    const customerId = database.addCustomer({
        name: "Atul Pandey",
        email: "atul@example.com"
    });

    const categoryId = database.addCategory("Computing");

    const laptopId = database.addProduct({
        categoryId,
        name: "Business Laptop",
        price: 6500000,
        stock: 10
    });

    const mouseId = database.addProduct({
        categoryId,
        name: "Wireless Mouse",
        price: 120000,
        stock: 20
    });

    const orderId = await database.transaction(async tx => {
        return tx.addOrder(customerId, [
            { productId: laptopId, quantity: 1 },
            { productId: mouseId, quantity: 2 }
        ]);
    });

    console.log("\nORDER:", database.tables.orders.get(orderId));

    await database.transaction(async tx => {
        tx.updateOrderStatus(orderId, "CONFIRMED", 0);
    });

    console.log("\nCUSTOMER ORDERS:");
    console.log(database.getCustomerOrders(customerId));

    // Failed transaction must not consume stock.
    const previousStock = database.tables.products.get(laptopId).stock;

    try {
        await database.transaction(async tx => {
            tx.addOrder(customerId, [
                { productId: laptopId, quantity: 100 }
            ]);
        });
    } catch (error) {
        console.log("\nEXPECTED FAILURE:", error.message);
    }

    assert.equal(
        database.tables.products.get(laptopId).stock,
        previousStock
    );

    // Unique email enforcement.
    try {
        database.addCustomer({
            name: "Duplicate Customer",
            email: "ATUL@example.com"
        });
    } catch (error) {
        console.log("UNIQUE CONSTRAINT:", error.message);
    }

    console.log("\nINTEGRITY REPORT:", database.integrityReport());

    console.log("\nAUDIT EVENTS:", database.auditLog.length);

    console.log("\nFINAL INVENTORY:");

    for (const product of database.tables.products.values()) {
        console.log({
            name: product.name,
            stock: product.stock,
            version: product.version
        });
    }
}

main().catch(error => {
    console.error("APPLICATION FAILURE:", error.message);
    process.exitCode = 1;
});
