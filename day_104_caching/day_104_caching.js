"use strict";

/**
 * Multi-layer caching engine.
 * Supports:
 * - Application caching
 * - HTTP Cache-Control directives
 * - Browser-cache simulation
 * - TTL expiration
 * - LRU eviction
 * - Tag-based invalidation
 * - Cache statistics
 */

class CacheEngine {
    constructor(maxEntries = 1000) {
        if (!Number.isSafeInteger(maxEntries) || maxEntries < 1) {
            throw new TypeError("Capacity must be a positive safe integer");
        }

        this.maxEntries = maxEntries;
        this.entries = new Map();

        this.statsData = {
            hits: 0,
            misses: 0,
            writes: 0,
            evictions: 0,
            invalidations: 0,
            expirations: 0
        };
    }

    validateKey(key) {
        if (
            typeof key !== "string" ||
            key.trim().length === 0 ||
            key.length > 2048
        ) {
            throw new TypeError("Invalid cache key");
        }
    }

    parseCacheControl(header) {
        if (typeof header !== "string") {
            throw new TypeError("Cache-Control must be a string");
        }

        const directives = new Map();

        for (const part of header.split(",")) {
            const directive = part.trim();

            if (!directive) continue;

            const separator = directive.indexOf("=");

            if (separator === -1) {
                directives.set(directive.toLowerCase(), true);
            } else {
                const name = directive
                    .slice(0, separator)
                    .trim()
                    .toLowerCase();

                const value = directive
                    .slice(separator + 1)
                    .trim()
                    .replace(/^"|"$/g, "");

                directives.set(name, value);
            }
        }

        return directives;
    }

    put(
        key,
        value,
        {
            ttl = 60,
            tags = [],
            cacheControl = "",
            etag = ""
        } = {}
    ) {
        this.validateKey(key);

        if (typeof value !== "string" || value.length > 10_000_000) {
            throw new TypeError("Invalid cache value");
        }

        if (
            typeof ttl !== "number" ||
            !Number.isFinite(ttl) ||
            ttl < 0
        ) {
            throw new TypeError("TTL must be a finite non-negative number");
        }

        if (!Array.isArray(tags) ||
            tags.some(tag =>
                typeof tag !== "string" ||
                !tag.trim() ||
                tag.length > 256
            )) {
            throw new TypeError("Invalid cache tags");
        }

        if (typeof etag !== "string" || etag.length > 512) {
            throw new TypeError("Invalid ETag");
        }

        const directives = this.parseCacheControl(cacheControl);

        if (directives.has("max-age")) {
            const maxAge = Number(directives.get("max-age"));

            if (!Number.isFinite(maxAge) || maxAge < 0) {
                throw new TypeError("Invalid max-age");
            }

            ttl = maxAge;
        }

        if (directives.has("no-store")) {
            this.entries.delete(key);
            return false;
        }

        const expiresAt = Date.now() + ttl * 1000;

        if (!Number.isFinite(expiresAt)) {
            throw new TypeError("Expiration timestamp is invalid");
        }

        this.entries.delete(key);

        this.entries.set(key, {
            value,
            expiresAt,
            tags: new Set(tags),
            noCache: directives.has("no-cache"),
            etag
        });

        this.statsData.writes++;

        this.cleanup();

        while (this.entries.size > this.maxEntries) {
            const oldestKey = this.entries.keys().next().value;

            this.entries.delete(oldestKey);
            this.statsData.evictions++;
        }

        return true;
    }

    get(key) {
        this.validateKey(key);

        const entry = this.entries.get(key);

        if (!entry) {
            this.statsData.misses++;
            return null;
        }

        if (Date.now() >= entry.expiresAt) {
            this.entries.delete(key);
            this.statsData.expirations++;
            this.statsData.misses++;
            return null;
        }

        if (entry.noCache) {
            this.statsData.misses++;
            return null;
        }

        // Map insertion order represents LRU order.
        this.entries.delete(key);
        this.entries.set(key, entry);

        this.statsData.hits++;

        return entry.value;
    }

    invalidate(key) {
        this.validateKey(key);

        const removed = this.entries.delete(key);

        if (removed) {
            this.statsData.invalidations++;
        }

        return removed;
    }

    invalidateTag(tag) {
        if (typeof tag !== "string" || !tag.trim()) {
            throw new TypeError("Invalid tag");
        }

        let removed = 0;

        for (const [key, entry] of this.entries) {
            if (entry.tags.has(tag)) {
                this.entries.delete(key);
                removed++;
            }
        }

        this.statsData.invalidations += removed;

        return removed;
    }

    invalidateAll() {
        const removed = this.entries.size;

        this.entries.clear();
        this.statsData.invalidations += removed;

        return removed;
    }

    cleanup() {
        const now = Date.now();
        let removed = 0;

        for (const [key, entry] of this.entries) {
            if (now >= entry.expiresAt) {
                this.entries.delete(key);
                removed++;
            }
        }

        this.statsData.expirations += removed;

        return removed;
    }

    stats() {
        this.cleanup();

        const { hits, misses } = this.statsData;
        const total = hits + misses;

        return {
            ...this.statsData,
            entries: this.entries.size,
            capacity: this.maxEntries,
            hitRate: total ? hits / total : 0
        };
    }

    keys() {
        this.cleanup();
        return [...this.entries.keys()];
    }
}

function demonstrate() {
    const cache = new CacheEngine(3);

    console.log("APPLICATION CACHE");

    cache.put("user:101", '{"id":101,"name":"Alice"}', {
        ttl: 120,
        tags: ["users", "profile"]
    });

    console.log("User:", cache.get("user:101"));

    console.log("\nHTTP CACHE");

    cache.put("api:products", '[{"id":1,"name":"Laptop"}]', {
        ttl: 300,
        tags: ["products"],
        cacheControl: "public, max-age=300",
        etag: '"products-v1"'
    });

    console.log("Products:", cache.get("api:products"));

    console.log("\nBROWSER CACHE");

    cache.put("browser:/assets/app.js",
        "console.log('Application loaded');", {
            ttl: 3600,
            cacheControl: "public, max-age=3600",
            tags: ["static-assets"]
        }
    );

    console.log("Asset:", cache.get("browser:/assets/app.js"));

    console.log("\nCACHE INVALIDATION");

    console.log(
        "Invalidated:",
        cache.invalidateTag("products")
    );

    console.log("Products:", cache.get("api:products"));

    console.log("\nNO-STORE POLICY");

    console.log(
        "Stored:",
        cache.put("private:session", "sensitive-data", {
            ttl: 60,
            cacheControl: "private, no-store"
        })
    );

    console.log("Session:", cache.get("private:session"));

    console.log("\nNO-CACHE POLICY");

    cache.put("api:live", '{"status":"active"}', {
        ttl: 60,
        cacheControl: "no-cache"
    });

    console.log("Live:", cache.get("api:live"));

    console.log("\nCACHE STATISTICS");
    console.log(JSON.stringify(cache.stats(), null, 2));
}

function main() {
    const args = process.argv.slice(2);
    let capacity = 1000;

    if (args.length > 1 ||
        (args.length === 1 && !/^\d+$/.test(args[0]))) {
        console.error("Usage: node cache.js [capacity]");
        process.exitCode = 1;
        return;
    }

    if (args.length === 1) {
        capacity = Number(args[0]);
    }

    try {
        const cache = new CacheEngine(capacity);

        if (capacity === 1000) {
            demonstrate();
        } else {
            cache.put("example", "Hello, Cache!", { ttl: 60 });

            console.log(JSON.stringify({
                value: cache.get("example"),
                statistics: cache.stats()
            }, null, 2));
        }
    } catch (error) {
        console.error("Cache error:", error.message);
        process.exitCode = 1;
    }
}

if (require.main === module) {
    main();
}

module.exports = { CacheEngine };
