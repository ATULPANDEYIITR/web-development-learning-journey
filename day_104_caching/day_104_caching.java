import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/**
 * Multi-layer caching engine.
 *
 * Supports:
 * - Application caching
 * - HTTP Cache-Control directives
 * - Browser-cache simulation
 * - TTL expiration
 * - LRU eviction
 * - Tag-based invalidation
 * - Cache statistics
 */
public class CacheEngine {

    private static final int MAX_KEY_LENGTH = 2048;
    private static final int MAX_VALUE_LENGTH = 10_000_000;

    private static class CacheEntry {
        String value;
        long expiresAt;
        Set<String> tags;
        boolean noCache;
        String etag;

        CacheEntry(
                String value,
                long expiresAt,
                Set<String> tags,
                boolean noCache,
                String etag
        ) {
            this.value = value;
            this.expiresAt = expiresAt;
            this.tags = new HashSet<>(tags);
            this.noCache = noCache;
            this.etag = etag;
        }
    }

    private final int capacity;

    // Access-order LinkedHashMap implements LRU ordering.
    private final LinkedHashMap<String, CacheEntry> entries =
            new LinkedHashMap<>(16, 0.75f, true);

    private final Map<String, Long> stats = new HashMap<>();

    public CacheEngine(int capacity) {
        if (capacity < 1) {
            throw new IllegalArgumentException(
                    "Capacity must be positive"
            );
        }

        this.capacity = capacity;

        for (String name : new String[]{
                "hits",
                "misses",
                "writes",
                "evictions",
                "invalidations",
                "expirations"
        }) {
            stats.put(name, 0L);
        }
    }

    private void increment(String name) {
        stats.put(name, stats.get(name) + 1);
    }

    private void validateKey(String key) {
        if (key == null ||
                key.isBlank() ||
                key.length() > MAX_KEY_LENGTH) {
            throw new IllegalArgumentException("Invalid cache key");
        }
    }

    private Map<String, String> parseCacheControl(String header) {
        if (header == null) {
            throw new IllegalArgumentException(
                    "Cache-Control cannot be null"
            );
        }

        Map<String, String> directives = new HashMap<>();

        for (String part : header.split(",")) {
            String directive = part.trim();

            if (directive.isEmpty()) {
                continue;
            }

            int separator = directive.indexOf('=');

            if (separator < 0) {
                directives.put(
                        directive.toLowerCase(),
                        "true"
                );
            } else {
                String name = directive.substring(0, separator)
                        .trim()
                        .toLowerCase();

                String value = directive.substring(separator + 1)
                        .trim()
                        .replaceAll("^\"|\"$", "");

                directives.put(name, value);
            }
        }

        return directives;
    }

    public synchronized boolean put(
            String key,
            String value,
            long ttlSeconds,
            Set<String> tags,
            String cacheControl,
            String etag
    ) {
        validateKey(key);

        if (value == null || value.length() > MAX_VALUE_LENGTH) {
            throw new IllegalArgumentException("Invalid cache value");
        }

        if (ttlSeconds < 0) {
            throw new IllegalArgumentException("Invalid TTL");
        }

        if (tags == null || etag == null ||
                etag.length() > 512) {
            throw new IllegalArgumentException("Invalid metadata");
        }

        for (String tag : tags) {
            if (tag == null || tag.isBlank() || tag.length() > 256) {
                throw new IllegalArgumentException("Invalid cache tag");
            }
        }

        Map<String, String> directives =
                parseCacheControl(cacheControl);

        if (directives.containsKey("max-age")) {
            try {
                ttlSeconds = Long.parseLong(
                        directives.get("max-age")
                );

                if (ttlSeconds < 0) {
                    throw new NumberFormatException();
                }
            } catch (NumberFormatException exception) {
                throw new IllegalArgumentException(
                        "Invalid Cache-Control max-age"
                );
            }
        }

        if (directives.containsKey("no-store")) {
            entries.remove(key);
            return false;
        }

        long now = System.currentTimeMillis();
        long duration;

        try {
            duration = Math.multiplyExact(ttlSeconds, 1000L);
        } catch (ArithmeticException exception) {
            throw new IllegalArgumentException("TTL is too large");
        }

        if (duration > Long.MAX_VALUE - now) {
            throw new IllegalArgumentException("TTL is too large");
        }

        long expiresAt = now + duration;

        CacheEntry entry = new CacheEntry(
                value,
                expiresAt,
                tags,
                directives.containsKey("no-cache"),
                etag
        );

        entries.put(key, entry);

        increment("writes");

        cleanup();

        while (entries.size() > capacity) {
            Iterator<String> iterator =
                    entries.keySet().iterator();

            iterator.next();
            iterator.remove();

            increment("evictions");
        }

        return true;
    }

    public synchronized String get(String key) {
        validateKey(key);

        CacheEntry entry = entries.get(key);

        if (entry == null) {
            increment("misses");
            return null;
        }

        if (System.currentTimeMillis() >= entry.expiresAt) {
            entries.remove(key);
            increment("expirations");
            increment("misses");
            return null;
        }

        if (entry.noCache) {
            increment("misses");
            return null;
        }

        increment("hits");

        return entry.value;
    }

    public synchronized boolean invalidate(String key) {
        validateKey(key);

        boolean removed = entries.remove(key) != null;

        if (removed) {
            increment("invalidations");
        }

        return removed;
    }

    public synchronized int invalidateTag(String tag) {
        if (tag == null || tag.isBlank()) {
            throw new IllegalArgumentException("Invalid tag");
        }

        int removed = 0;

        Iterator<Map.Entry<String, CacheEntry>> iterator =
                entries.entrySet().iterator();

        while (iterator.hasNext()) {
            Map.Entry<String, CacheEntry> entry = iterator.next();

            if (entry.getValue().tags.contains(tag)) {
                iterator.remove();
                removed++;
            }
        }

        stats.put(
                "invalidations",
                stats.get("invalidations") + removed
        );

        return removed;
    }

    public synchronized int invalidateAll() {
        int removed = entries.size();

        entries.clear();

        stats.put(
                "invalidations",
                stats.get("invalidations") + removed
        );

        return removed;
    }

    public synchronized int cleanup() {
        long now = System.currentTimeMillis();
        int removed = 0;

        Iterator<Map.Entry<String, CacheEntry>> iterator =
                entries.entrySet().iterator();

        while (iterator.hasNext()) {
            if (now >= iterator.next().getValue().expiresAt) {
                iterator.remove();
                removed++;
            }
        }

        stats.put(
                "expirations",
                stats.get("expirations") + removed
        );

        return removed;
    }

    public synchronized void printStats() {
        cleanup();

        long hits = stats.get("hits");
        long misses = stats.get("misses");
        long total = hits + misses;

        double hitRate = total == 0
                ? 0.0
                : (double) hits / total;

        System.out.println("\nCACHE STATISTICS");

        System.out.println("Hits: " + hits);
        System.out.println("Misses: " + misses);
        System.out.println("Writes: " + stats.get("writes"));
        System.out.println("Evictions: " + stats.get("evictions"));
        System.out.println("Invalidations: " +
                stats.get("invalidations"));
        System.out.println("Expirations: " +
                stats.get("expirations"));
        System.out.println("Entries: " + entries.size());
        System.out.println("Capacity: " + capacity);
        System.out.printf("Hit rate: %.4f%n", hitRate);
    }

    public static void main(String[] args) {
        try {
            int capacity = 1000;

            if (args.length > 1) {
                throw new IllegalArgumentException(
                        "Usage: java CacheEngine [capacity]"
                );
            }

            if (args.length == 1) {
                capacity = Integer.parseInt(args[0]);
            }

            CacheEngine cache = new CacheEngine(capacity);

            System.out.println("APPLICATION CACHE");

            cache.put(
                    "user:101",
                    "{\"id\":101,\"name\":\"Alice\"}",
                    120,
                    Set.of("users", "profile"),
                    "",
                    ""
            );

            System.out.println("User: " + cache.get("user:101"));

            System.out.println("\nHTTP CACHE");

            cache.put(
                    "api:products",
                    "[{\"id\":1,\"name\":\"Laptop\"}]",
                    300,
                    Set.of("products"),
                    "public, max-age=300",
                    "\"products-v1\""
            );

            System.out.println(
                    "Products: " + cache.get("api:products")
            );

            System.out.println("\nBROWSER CACHE");

            cache.put(
                    "browser:/assets/app.js",
                    "console.log('Application loaded');",
                    3600,
                    Set.of("static-assets"),
                    "public, max-age=3600",
                    ""
            );

            System.out.println(
                    "Asset: " + cache.get("browser:/assets/app.js")
            );

            System.out.println("\nCACHE INVALIDATION");

            System.out.println(
                    "Invalidated: " + cache.invalidateTag("products")
            );

            System.out.println(
                    "Products after invalidation: " +
                            cache.get("api:products")
            );

            System.out.println("\nNO-STORE POLICY");

            System.out.println(
                    "Stored: " + cache.put(
                            "private:session",
                            "sensitive-data",
                            60,
                            Set.of(),
                            "private, no-store",
                            ""
                    )
            );

            System.out.println("\nNO-CACHE POLICY");

            cache.put(
                    "api:live",
                    "{\"status\":\"active\"}",
                    60,
                    Set.of(),
                    "no-cache",
                    ""
            );

            System.out.println("Live: " + cache.get("api:live"));

            cache.printStats();

        } catch (IllegalArgumentException exception) {
            System.err.println("Error: " + exception.getMessage());
            System.exit(1);
        }
    }
}
