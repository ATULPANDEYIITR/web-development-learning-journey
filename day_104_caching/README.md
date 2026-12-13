# Multi-Layer Caching Engine

A collection of five independent implementations demonstrating browser caching, HTTP caching, application caching, cache expiration, LRU eviction, and cache invalidation.

## 1. Problem Statement

Caching temporarily stores frequently accessed data so that applications can retrieve it faster without repeatedly accessing the original data source.

A caching system should:

- Store frequently requested information.
- Reduce repeated database and network requests.
- Improve application response times.
- Support configurable expiration periods.
- Enforce cache capacity limits.
- Remove stale or outdated information.
- Support HTTP caching policies.
- Protect sensitive information from inappropriate caching.
- Provide cache performance statistics.

This project implements the same caching functionality independently in Python, JavaScript, C++17, Java 17, and PostgreSQL.

## 2. Caching Concepts

### 2.1 Browser Caching

Browser caching stores website resources locally.

Examples include:

- HTML documents.
- CSS stylesheets.
- JavaScript files.
- Images.
- Fonts.
- Static resources.

Typical HTTP headers:

- `Cache-Control: public, max-age=3600`
- `Cache-Control: private, max-age=300`
- `Cache-Control: no-cache`
- `Cache-Control: no-store`

A browser can reuse a fresh cached response without contacting the server.

### 2.2 HTTP Caching

HTTP caching reduces unnecessary communication between clients, proxies, CDNs, and origin servers.

Important concepts:

- Cache-Control: Defines caching behavior.
- ETag: Identifies a particular representation.
- Last-Modified: Identifies when a resource changed.
- If-None-Match: Supports conditional validation.
- If-Modified-Since: Supports date-based validation.
- 304 Not Modified: Indicates that a cached representation remains valid.

This project stores ETag metadata and recognizes the primary Cache-Control directives.

A production HTTP implementation should also implement conditional requests and complete HTTP freshness calculations.

### 2.3 Application Caching

Application caching stores frequently requested application data.

Examples:

- User profiles.
- Product information.
- Database query results.
- Configuration settings.
- API responses.
- Computed results.

The implementations provide key-value caching with expiration and invalidation.

### 2.4 Cache Invalidation

Cache invalidation removes cached information when it becomes outdated.

This project supports:

1. Key-based invalidation.
2. Tag-based invalidation.
3. Complete cache invalidation.
4. Automatic expiration.
5. Capacity-based eviction.

Tag-based invalidation allows related entries to be removed together.

For example, invalidating the `products` tag removes every cached entry associated with that tag.

## 3. Architecture

The implementations use the following logical architecture:

    Application
        |
        v
    Cache Engine
        |
        +---- Cache Key
        |
        +---- Cached Value
        |
        +---- Expiration Time
        |
        +---- Cache Tags
        |
        +---- HTTP Cache Policy
        |
        +---- ETag Metadata
        |
        v
    Cache Management
        |
        +---- Cache Retrieval
        |
        +---- Cache Insertion
        |
        +---- TTL Expiration
        |
        +---- LRU Eviction
        |
        +---- Tag Invalidation
        |
        +---- Statistics

## 4. Cache Management Policies

### 4.1 TTL

Time To Live defines how long an entry remains valid.

Example:

    TTL = 60 seconds

After expiration, the cached entry cannot be returned.

### 4.2 LRU Eviction

Least Recently Used removes the entry that has not been accessed for the longest time when the cache reaches capacity.

Example:

    Cache capacity = 3

    Insert A
    Insert B
    Insert C
    Access A
    Insert D

    Result:
    B is evicted.

LRU helps retain frequently accessed information.

### 4.3 Cache-Control Directives

| Directive | Behavior |
|---|---|
| public | Allows shared-cache storage |
| private | Restricts storage to private caches |
| max-age | Defines maximum freshness duration |
| no-cache | Requires validation before reuse |
| no-store | Prevents storage |

Important: `no-cache` does not mean that an entry cannot be stored. It means that the stored response must be validated before reuse.

The demonstration treats `no-cache` entries as cache misses because it does not implement an origin-server revalidation workflow.

The `private` directive is parsed as metadata but does not provide multi-user isolation. Production systems must implement appropriate cache partitioning.

## 5. Implementation Details

### Python

File: cache.py

Features:

- OrderedDict-based LRU management.
- Dataclasses for cache entries.
- Thread-safe operations using RLock.
- Monotonic clock for expiration.
- Cache-Control parsing.
- Tag-based invalidation.
- Statistics and cleanup.

Python uses `time.monotonic()` to avoid wall-clock adjustments affecting TTL calculations.

### JavaScript

File: cache.js

Features:

- Native Map for cache storage.
- Map insertion order for LRU management.
- Date.now() for expiration.
- Set for cache tags.
- Native exception handling.
- Cache-Control parsing.

The implementation uses Node.js built-in modules only.

### C++17

File: cache.cpp

Features:

- unordered_map for constant-average-time lookup.
- list for LRU ordering.
- std::optional for cache misses.
- std::chrono::steady_clock for expiration.
- std::mutex for thread-safe operations.
- STL containers for metadata management.

The list and hash map provide efficient cache access and eviction.

### Java 17

File: CacheEngine.java

Features:

- LinkedHashMap with access-order enabled.
- HashMap for statistics.
- HashSet for cache tags.
- System.currentTimeMillis() for expiration.
- Synchronized methods for thread safety.
- Iterator-based eviction and invalidation.

LinkedHashMap maintains access order, simplifying LRU implementation.

### PostgreSQL

File: cache.sql

Features:

- Dedicated caching schema.
- JSONB cache values.
- Configurable cache capacity.
- TTL-based expiration.
- GIN index for cache tags.
- Indexes for expiration and access time.
- PL/pgSQL cache operations.
- Advisory transaction locks for capacity management.
- Persistent cache statistics.

PostgreSQL stores cache entries as database records.

The database implementation is useful when cache persistence across application restarts is required.

The SQL implementation serializes capacity management and protects individual-key reads with advisory transaction locks. High-throughput deployments should evaluate lock contention and consider Redis or another dedicated cache service.

## 6. Execution Instructions

### 6.1 Python

Requirements:

- Python 3.9 or newer.
- No external dependencies.

Run:

    python cache.py

Custom capacity:

    python cache.py --capacity 500

### 6.2 JavaScript

Requirements:

- Node.js 18 or newer.
- No external dependencies.

Run:

    node cache.js

Custom capacity:

    node cache.js 500

### 6.3 C++17

Requirements:

- C++17-compatible compiler.
- GCC, Clang, or compatible compiler.

Compile:

    g++ -std=c++17 -O2 -pthread cache.cpp -o cache

Run:

    ./cache

Custom capacity:

    ./cache 500

On Windows with MinGW:

    g++ -std=c++17 -O2 -pthread cache.cpp -o cache.exe

    .\cache.exe

### 6.4 Java 17

Requirements:

- JDK 17 or newer.

Compile:

    javac CacheEngine.java

Run:

    java CacheEngine

Custom capacity:

    java CacheEngine 500

### 6.5 PostgreSQL

Requirements:

- PostgreSQL 15 or newer.
- Permission to create schemas, tables, indexes, and functions.

Execute:

    psql -U postgres -d your_database -f cache.sql

The script creates the `caching` schema and its required database objects.

Example database operations:

    SELECT caching.cache_put(
        'user:101',
        '{"id":101,"name":"Alice"}'::JSONB,
        120,
        ARRAY['users'],
        'public, max-age=120',
        '"user-v1"'
    );

    SELECT caching.cache_get('user:101');

    SELECT caching.cache_invalidate('user:101');

    SELECT caching.cache_invalidate_tag('users');

    SELECT * FROM caching.cache_stats();

## 7. Input Validation and Security

The implementations validate:

- Empty cache keys.
- Excessively long keys.
- Invalid TTL values.
- Invalid Cache-Control max-age values.
- Invalid tags.
- Excessively large values.
- Invalid ETag metadata.
- Invalid cache capacities.

Security considerations:

1. Never cache authentication tokens or passwords in shared caches.
2. Use `no-store` for sensitive responses that must not be retained.
3. Include tenant or user identity in cache keys when data is user-specific.
4. Avoid cache-key collisions between different resource types.
5. Do not trust client-controlled cache keys without validation.
6. Protect cache invalidation operations with authorization.
7. Use HTTPS for network communication.
8. Avoid storing sensitive information in publicly accessible CDN caches.
9. Apply memory limits to production application caches.
10. Consider cache poisoning and cache-deception attacks when designing HTTP cache keys.

The examples are local caching engines, not complete browser implementations or production HTTP proxy servers.

## 8. Cache Performance

### Time Complexity

Let:

- n = Number of cache entries.
- k = Number of entries matching an invalidation tag.

| Operation | Python | JavaScript | C++17 | Java 17 |
|---|---|---|---|---|
| Get | O(1) average | O(1) average | O(1) average | O(1) average |
| Insert | O(1) average | O(1) average | O(1) average | O(1) average |
| LRU eviction | O(1) | O(1) | O(1) | O(1) |
| Key invalidation | O(1) average | O(1) average | O(1) average | O(1) average |
| Tag invalidation | O(n) | O(n) | O(n) | O(n) |
| Full invalidation | O(n) | O(n) | O(n) | O(n) |
| Full expiration cleanup | O(n) | O(n) | O(n) | O(n) |

The SQL implementation has additional database and index costs.

Its tag invalidation uses a GIN index, while LRU capacity enforcement requires ordering candidate entries by access time.

### Space Complexity

The in-memory implementations require:

    O(n + total tag metadata + cached value sizes)

The PostgreSQL implementation requires storage for cache records, indexes, metadata, and statistics.

## 9. Cache Statistics

Each implementation tracks:

| Metric | Description |
|---|---|
| Hits | Successful cache retrievals |
| Misses | Unsuccessful cache retrievals |
| Writes | Successful cache insertions |
| Evictions | Entries removed because of capacity |
| Invalidations | Entries explicitly removed |
| Expirations | Entries removed after TTL |
| Entries | Current number of stored entries |
| Capacity | Maximum permitted entries |
| Hit Rate | Hits divided by total retrieval attempts |

Hit rate:

    Hit Rate = Cache Hits / (Cache Hits + Cache Misses)

A higher hit rate generally indicates better cache reuse, but it does not independently establish better application performance.

## 10. Testing and Validation

The demonstration exercises the following scenarios:

1. Insert an application cache entry.
2. Retrieve a previously inserted value.
3. Insert an HTTP response with max-age.
4. Insert a browser static asset.
5. Invalidate an entry using its tag.
6. Verify that invalidated entries produce misses.
7. Verify that no-store prevents storage.
8. Verify that no-cache entries are not returned without revalidation.
9. Display cache statistics.

Additional recommended tests:

- Retrieve a nonexistent key.
- Retrieve an expired entry.
- Insert more entries than the configured capacity.
- Verify LRU eviction after repeated accesses.
- Invalidate a nonexistent key.
- Invalidate a nonexistent tag.
- Insert multiple entries with the same tag.
- Test zero-second TTL.
- Test invalid negative TTL.
- Test oversized keys and values.
- Test concurrent access.
- Test database transaction rollback.
- Test application restart behavior.

## 11. Production Considerations

These implementations demonstrate core caching algorithms and policies. They are not interchangeable with a complete production caching infrastructure.

For larger deployments, consider:

- Redis for distributed application caching.
- Memcached for distributed in-memory key-value caching.
- CDN caching for geographically distributed static and dynamic resources.
- Browser HTTP caching for client-side resource reuse.
- Reverse-proxy caching for frequently requested HTTP responses.
- Database query caching where appropriate.
- Event-driven invalidation for data consistency.
- Cache warming for frequently requested resources.
- Distributed invalidation through messaging systems.
- Monitoring cache hit rates, memory use, and latency.

For HTTP caching, production systems should also implement ETag validation, Last-Modified handling, Vary-based cache partitioning, Age, Date, shared-cache restrictions, authorization rules, and complete RFC 9111 freshness and revalidation behavior.

For distributed systems, TTL alone does not guarantee consistency. Cache invalidation should be coordinated with database updates and other application instances.

## 12. Learning Outcomes

After implementing this project, the learner should understand:

1. Browser caching fundamentals.
2. HTTP Cache-Control directives.
3. Application-level caching.
4. TTL-based expiration.
5. LRU cache eviction.
6. Cache invalidation strategies.
7. Tag-based cache management.
8. Hash maps and linked-list-based cache structures.
9. Thread-safe cache operations.
10. PostgreSQL-based cache persistence.
11. Cache performance measurement.
12. Security considerations in shared caching systems.

## 13. Conclusion

This project provides five independent implementations of a common caching engine.

The implementations demonstrate how caching reduces repeated data retrieval, how expiration controls data freshness, how LRU manages limited capacity, and how invalidation maintains cache correctness.

The same underlying functionality is implemented using native data structures and language-specific engineering practices in Python, JavaScript, C++17, Java 17, and PostgreSQL.
