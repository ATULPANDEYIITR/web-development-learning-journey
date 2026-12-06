"use strict";

/*
 * Relational ORM and Query Engine
 *
 * Engineering perspective:
 * - Metadata-driven entity mapping
 * - Asynchronous persistence adapter
 * - Identity map
 * - Unit of Work
 * - Change tracking
 * - Relationship management
 * - Parameterized query compilation
 * - Migration versioning
 * - Event-driven persistence
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { EventEmitter } = require("node:events");
const assert = require("node:assert/strict");

// ============================================================
// 1. ERRORS
// ============================================================

class ORMError extends Error {}
class ValidationError extends ORMError {}
class ConstraintError extends ORMError {}
class NotFoundError extends ORMError {}

// ============================================================
// 2. MODEL METADATA
// ============================================================

class EntityMetadata {
    constructor(name, table, fields, primaryKey = "id") {
        this.name = name;
        this.table = table;
        this.fields = Object.freeze([...fields]);
        this.primaryKey = primaryKey;

        if (!this.fields.includes(primaryKey)) {
            throw new ValidationError(
                `Primary key missing from ${name}`
            );
        }
    }

    validate(entity) {
        for (const field of this.fields) {
            if (!(field in entity)) {
                throw new ValidationError(
                    `${this.name}.${field} is missing`
                );
            }
        }

        for (const field of this.fields) {
            const value = entity[field];

            if (
                typeof value === "string" &&
                value.length > 10000
            ) {
                throw new ValidationError(
                    `${field} exceeds maximum size`
                );
            }
        }
    }

    toRow(entity) {
        const row = {};

        for (const field of this.fields) {
            row[field] = entity[field];
        }

        return row;
    }
}

const metadata = new Map([
    [
        "User",
        new EntityMetadata(
            "User",
            "users",
            ["id", "name", "email"]
        )
    ],
    [
        "Post",
        new EntityMetadata(
            "Post",
            "posts",
            ["id", "userId", "title", "content"]
        )
    ],
    [
        "Comment",
        new EntityMetadata(
            "Comment",
            "comments",
            ["id", "postId", "body"]
        )
    ]
]);

// ============================================================
// 3. ENTITY MODELS
// ============================================================

class User {
    constructor(id, name, email) {
        this.id = id;
        this.name = name;
        this.email = email;
    }
}

class Post {
    constructor(id, userId, title, content) {
        this.id = id;
        this.userId = userId;
        this.title = title;
        this.content = content;
    }
}

class Comment {
    constructor(id, postId, body) {
        this.id = id;
        this.postId = postId;
        this.body = body;
    }
}

// ============================================================
// 4. IN-MEMORY RELATIONAL ADAPTER
// ============================================================

class MemoryAdapter {
    constructor() {
        this.tables = new Map([
            ["users", new Map()],
            ["posts", new Map()],
            ["comments", new Map()]
        ]);

        this.sequences = new Map([
            ["users", 0],
            ["posts", 0],
            ["comments", 0]
        ]);
    }

    async insert(table, row) {
        const records = this.tables.get(table);

        if (!records) {
            throw new ORMError(`Unknown table: ${table}`);
        }

        const id = row.id ?? this.sequences.get(table) + 1;

        if (records.has(id)) {
            throw new ConstraintError("Duplicate primary key");
        }

        this.sequences.set(
            table,
            Math.max(this.sequences.get(table), id)
        );

        const saved = { ...row, id };

        if (table === "posts" && !this.tables.get("users").has(saved.userId)) {
            throw new ConstraintError("Post author does not exist");
        }

        if (table === "comments" && !this.tables.get("posts").has(saved.postId)) {
            throw new ConstraintError("Comment post does not exist");
        }

        records.set(id, saved);

        return { ...saved };
    }

    async findById(table, id) {
        const row = this.tables.get(table)?.get(id);
        return row ? { ...row } : null;
    }

    async findAll(table) {
        return [...this.tables.get(table).values()]
            .map(row => ({ ...row }));
    }

    async update(table, id, changes) {
        const records = this.tables.get(table);
        const existing = records?.get(id);

        if (!existing) {
            throw new NotFoundError(`${table} record ${id} not found`);
        }

        const updated = { ...existing, ...changes, id };

        if (
            table === "posts" &&
            !this.tables.get("users").has(updated.userId)
        ) {
            throw new ConstraintError("Invalid post author");
        }

        records.set(id, updated);

        return { ...updated };
    }

    async delete(table, id) {
        const records = this.tables.get(table);

        if (!records.has(id)) {
            throw new NotFoundError(`${table} record ${id} not found`);
        }

        if (table === "posts") {
            for (const [commentId, comment] of this.tables.get("comments")) {
                if (comment.postId === id) {
                    this.tables.get("comments").delete(commentId);
                }
            }
        }

        if (table === "users") {
            for (const [postId, post] of this.tables.get("posts")) {
                if (post.userId === id) {
                    await this.delete("posts", postId);
                }
            }
        }

        records.delete(id);
    }
}

// ============================================================
// 5. QUERY BUILDER
// ============================================================

class QueryBuilder {
    constructor(table) {
        this.table = table;
        this.conditions = [];
        this.values = [];
        this.limitValue = null;
    }

    where(field, operator, value) {
        const allowed = new Set([
            "id",
            "user_id",
            "post_id",
            "name",
            "email",
            "title",
            "content",
            "body"
        ]);

        const operators = new Set(["=", "<>", ">", "<"]);

        if (!allowed.has(field) || !operators.has(operator)) {
            throw new ValidationError("Invalid query expression");
        }

        this.conditions.push(
            `${field} ${operator} $${this.values.length + 1}`
        );

        this.values.push(value);

        return this;
    }

    limit(value) {
        if (!Number.isInteger(value) || value < 1 || value > 1000) {
            throw new ValidationError("Limit must be between 1 and 1000");
        }

        this.limitValue = value;
        return this;
    }

    compile() {
        let sql = `SELECT * FROM ${this.table}`;

        if (this.conditions.length) {
            sql += " WHERE " + this.conditions.join(" AND ");
        }

        if (this.limitValue !== null) {
            sql += ` LIMIT ${this.limitValue}`;
        }

        return {
            sql,
            parameters: [...this.values]
        };
    }
}

// ============================================================
// 6. UNIT OF WORK
// ============================================================

class UnitOfWork {
    constructor(adapter) {
        this.adapter = adapter;
        this.pendingInserts = [];
        this.pendingUpdates = [];
        this.pendingDeletes = [];
    }

    persist(entityType, entity) {
        const meta = metadata.get(entityType);

        if (!meta) {
            throw new ValidationError("Unknown entity type");
        }

        meta.validate(entity);

        if (entity[meta.primaryKey] == null) {
            this.pendingInserts.push({ entityType, entity });
        } else {
            this.pendingUpdates.push({ entityType, entity });
        }
    }

    remove(entityType, entity) {
        this.pendingDeletes.push({ entityType, entity });
    }

    async commit() {
        // Prevalidate before performing persistence operations.
        for (const item of this.pendingInserts) {
            metadata.get(item.entityType).validate(item.entity);
        }

        for (const item of this.pendingUpdates) {
            metadata.get(item.entityType).validate(item.entity);
        }

        const snapshots = new Map();

        for (const [table, records] of this.adapter.tables) {
            snapshots.set(
                table,
                new Map(
                    [...records.entries()].map(
                        ([id, row]) => [id, { ...row }]
                    )
                )
            );
        }

        const oldSequences = new Map(this.adapter.sequences);

        try {
            for (const item of this.pendingInserts) {
                const meta = metadata.get(item.entityType);

                const saved = await this.adapter.insert(
                    meta.table,
                    meta.toRow(item.entity)
                );

                item.entity.id = saved.id;
            }

            for (const item of this.pendingUpdates) {
                const meta = metadata.get(item.entityType);

                await this.adapter.update(
                    meta.table,
                    item.entity.id,
                    meta.toRow(item.entity)
                );
            }

            for (const item of this.pendingDeletes) {
                const meta = metadata.get(item.entityType);

                await this.adapter.delete(
                    meta.table,
                    item.entity.id
                );
            }

            this.clear();

        } catch (error) {
            this.adapter.tables = snapshots;
            this.adapter.sequences = oldSequences;
            throw error;
        }
    }

    clear() {
        this.pendingInserts.length = 0;
        this.pendingUpdates.length = 0;
        this.pendingDeletes.length = 0;
    }
}

// ============================================================
// 7. ORM SESSION AND IDENTITY MAP
// ============================================================

class ORMSession extends EventEmitter {
    constructor(adapter) {
        super();

        this.adapter = adapter;
        this.identityMap = new Map();
        this.unitOfWork = new UnitOfWork(adapter);
    }

    identityKey(type, id) {
        return `${type}:${id}`;
    }

    async find(type, id) {
        const meta = metadata.get(type);

        if (!meta) {
            throw new ValidationError("Unknown entity type");
        }

        const key = this.identityKey(type, id);

        if (this.identityMap.has(key)) {
            return this.identityMap.get(key);
        }

        const row = await this.adapter.findById(meta.table, id);

        if (!row) {
            return null;
        }

        const entity = this.hydrate(type, row);

        this.identityMap.set(key, entity);

        return entity;
    }

    hydrate(type, row) {
        switch (type) {
            case "User":
                return new User(row.id, row.name, row.email);

            case "Post":
                return new Post(
                    row.id,
                    row.userId,
                    row.title,
                    row.content
                );

            case "Comment":
                return new Comment(row.id, row.postId, row.body);

            default:
                throw new ValidationError("Unsupported entity");
        }
    }

    async save(type, entity) {
        if (type === "User") {
            if (
                typeof entity.name !== "string" ||
                entity.name.trim().length < 2 ||
                !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(entity.email)
            ) {
                throw new ValidationError("Invalid user");
            }
        }

        if (type === "Post" && !entity.title.trim()) {
            throw new ValidationError("Post title cannot be empty");
        }

        this.unitOfWork.persist(type, entity);

        await this.unitOfWork.commit();

        this.identityMap.set(
            this.identityKey(type, entity.id),
            entity
        );

        this.emit("persisted", { type, id: entity.id });

        return entity;
    }

    async commentsFor(post) {
        const rows = await this.adapter.findAll("comments");

        return rows
            .filter(row => row.postId === post.id)
            .map(row => this.hydrate("Comment", row));
    }

    async postsFor(user) {
        const rows = await this.adapter.findAll("posts");

        return rows
            .filter(row => row.userId === user.id)
            .map(row => this.hydrate("Post", row));
    }

    async remove(type, entity) {
        this.unitOfWork.remove(type, entity);

        await this.unitOfWork.commit();

        this.identityMap.delete(
            this.identityKey(type, entity.id)
        );

        this.emit("deleted", { type, id: entity.id });
    }
}

// ============================================================
// 8. VERSIONED MIGRATION REGISTRY
// ============================================================

class MigrationRegistry {
    constructor() {
        this.applied = new Set();
        this.migrations = new Map();
    }

    register(version, description, apply) {
        if (
            !Number.isInteger(version) ||
            version <= 0 ||
            this.migrations.has(version)
        ) {
            throw new ValidationError("Invalid migration registration");
        }

        this.migrations.set(version, { description, apply });
    }

    async migrate(context) {
        const versions = [...this.migrations.keys()].sort(
            (a, b) => a - b
        );

        for (const version of versions) {
            if (this.applied.has(version)) {
                continue;
            }

            const migration = this.migrations.get(version);

            await migration.apply(context);

            this.applied.add(version);

            console.log(
                `Migration ${version}: ${migration.description}`
            );
        }
    }
}

// ============================================================
// 9. EXECUTABLE DEMONSTRATION
// ============================================================

async function main() {
    const adapter = new MemoryAdapter();
    const session = new ORMSession(adapter);

    session.on("persisted", event => {
        console.log("PERSISTED:", event);
    });

    session.on("deleted", event => {
        console.log("DELETED:", event);
    });

    const migrations = new MigrationRegistry();

    migrations.register(
        1,
        "Initialize relational tables",
        async context => {
            assert.equal(context.tables.size, 3);
        }
    );

    migrations.register(
        2,
        "Enable comment relationships",
        async context => {
            assert.ok(context.tables.has("comments"));
        }
    );

    await migrations.migrate(adapter);
    await migrations.migrate(adapter);

    const user = await session.save(
        "User",
        new User(null, "Atul Pandey", "atul@example.com")
    );

    const post = await session.save(
        "Post",
        new Post(
            null,
            user.id,
            "ORM Architecture",
            "Entity mapping and persistence context."
        )
    );

    const comment = await session.save(
        "Comment",
        new Comment(null, post.id, "Useful explanation")
    );

    // Identity map.
    assert.strictEqual(
        await session.find("User", user.id),
        user
    );

    // Relationship loading.
    const userPosts = await session.postsFor(user);
    const postComments = await session.commentsFor(post);

    assert.equal(userPosts.length, 1);
    assert.equal(postComments.length, 1);

    console.log("USER POSTS:", userPosts.length);
    console.log("POST COMMENTS:", postComments.length);

    // Query compilation uses parameters instead of interpolating values.
    const query = new QueryBuilder("posts")
        .where("user_id", "=", user.id)
        .where("title", "<>", "")
        .limit(10)
        .compile();

    console.log("QUERY:", query);

    assert.deepEqual(
        query.parameters,
        [user.id, ""]
    );

    // Failed foreign-key operation.
    try {
        await session.save(
            "Post",
            new Post(null, 99999, "Invalid", "Invalid author")
        );

        throw new Error("Expected foreign-key validation failure");
    } catch (error) {
        assert.ok(error instanceof ConstraintError);
        console.log("FOREIGN KEY FAILURE VERIFIED");
    }

    // Failed Unit of Work must restore adapter state.
    const before = adapter.tables.get("posts").size;

    const invalidWork = new UnitOfWork(adapter);

    invalidWork.persist(
        "Post",
        new Post(null, 99999, "Invalid", "Invalid author")
    );

    try {
        await invalidWork.commit();
    } catch (error) {
        assert.equal(adapter.tables.get("posts").size, before);
        console.log("UNIT OF WORK ROLLBACK VERIFIED");
    }

    // Delete a post and cascade its comments.
    await session.remove("Post", post);

    assert.equal(adapter.tables.get("comments").size, 0);
    assert.equal(await session.find("Post", post.id), null);

    console.log("RELATIONSHIP CASCADE VERIFIED");
    console.log("ALL JAVASCRIPT ORM TESTS PASSED");
}

main().catch(error => {
    console.error("APPLICATION FAILURE:", error.message);
    process.exitCode = 1;
});
