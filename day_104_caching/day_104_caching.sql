/*
===============================================================================
MULTI-LAYER CACHING ENGINE
PostgreSQL 15+

Features:
1. Application-level caching
2. HTTP Cache-Control directives
3. Browser-cache simulation
4. TTL expiration
5. LRU eviction
6. Tag-based invalidation
7. Cache statistics
8. Transaction-safe database operations

Run this complete script in a PostgreSQL database.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS caching;

CREATE TABLE IF NOT EXISTS caching.cache_config (
    config_id SMALLINT PRIMARY KEY DEFAULT 1,
    max_entries INTEGER NOT NULL DEFAULT 1000,
    CONSTRAINT valid_config_id CHECK (config_id = 1),
    CONSTRAINT valid_capacity CHECK (max_entries > 0)
);

INSERT INTO caching.cache_config(config_id, max_entries)
VALUES (1, 1000)
ON CONFLICT (config_id) DO NOTHING;


CREATE TABLE IF NOT EXISTS caching.cache_entries (
    cache_key TEXT PRIMARY KEY,
    cache_value JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    expires_at TIMESTAMPTZ NOT NULL,
    last_accessed_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    cache_tags TEXT[] NOT NULL DEFAULT '{}',
    no_cache BOOLEAN NOT NULL DEFAULT FALSE,
    etag TEXT,
    cache_control TEXT NOT NULL DEFAULT '',
    CONSTRAINT valid_cache_key CHECK (
        length(btrim(cache_key)) BETWEEN 1 AND 2048
    ),
    CONSTRAINT valid_expiration CHECK (
        expires_at >= created_at
    )
);

CREATE INDEX IF NOT EXISTS idx_cache_expiration
ON caching.cache_entries(expires_at);

CREATE INDEX IF NOT EXISTS idx_cache_lru
ON caching.cache_entries(last_accessed_at);

CREATE INDEX IF NOT EXISTS idx_cache_tags
ON caching.cache_entries USING GIN(cache_tags);


CREATE TABLE IF NOT EXISTS caching.cache_statistics (
    stat_id SMALLINT PRIMARY KEY DEFAULT 1,
    hits BIGINT NOT NULL DEFAULT 0,
    misses BIGINT NOT NULL DEFAULT 0,
    writes BIGINT NOT NULL DEFAULT 0,
    evictions BIGINT NOT NULL DEFAULT 0,
    invalidations BIGINT NOT NULL DEFAULT 0,
    expirations BIGINT NOT NULL DEFAULT 0,
    CONSTRAINT valid_stat_id CHECK (stat_id = 1)
);

INSERT INTO caching.cache_statistics(stat_id)
VALUES (1)
ON CONFLICT (stat_id) DO NOTHING;


-- Parse supported Cache-Control directives.
CREATE OR REPLACE FUNCTION caching.parse_cache_control(
    p_header TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_part TEXT;
    v_name TEXT;
    v_value TEXT;
    v_position INTEGER;
    v_result JSONB := '{}'::JSONB;
BEGIN
    IF p_header IS NULL THEN
        RAISE EXCEPTION 'Cache-Control cannot be NULL';
    END IF;

    FOREACH v_part IN ARRAY string_to_array(p_header, ',')
    LOOP
        v_part := btrim(v_part);

        IF v_part = '' THEN
            CONTINUE;
        END IF;

        v_position := strpos(v_part, '=');

        IF v_position = 0 THEN
            v_name := lower(v_part);
            v_value := 'true';
        ELSE
            v_name := lower(
                btrim(substring(v_part FROM 1 FOR v_position - 1))
            );

            v_value := btrim(
                substring(v_part FROM v_position + 1)
            );

            v_value := trim(both '"' FROM v_value);
        END IF;

        IF v_name !~ '^[a-z][a-z0-9_-]*$' THEN
            RAISE EXCEPTION 'Invalid Cache-Control directive';
        END IF;

        v_result := jsonb_set(
            v_result,
            ARRAY[v_name],
            to_jsonb(v_value),
            TRUE
        );
    END LOOP;

    RETURN v_result;
END;
$$;


-- Insert or update a cache entry.
CREATE OR REPLACE FUNCTION caching.cache_put(
    p_key TEXT,
    p_value JSONB,
    p_ttl_seconds DOUBLE PRECISION DEFAULT 60,
    p_tags TEXT[] DEFAULT '{}',
    p_cache_control TEXT DEFAULT '',
    p_etag TEXT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_directives JSONB;
    v_ttl DOUBLE PRECISION;
    v_expiration TIMESTAMPTZ;
    v_capacity INTEGER;
    v_evicted INTEGER := 0;
BEGIN
    IF p_key IS NULL
       OR length(btrim(p_key)) = 0
       OR length(p_key) > 2048 THEN
        RAISE EXCEPTION 'Invalid cache key';
    END IF;

    IF p_value IS NULL THEN
        RAISE EXCEPTION 'Cache value cannot be NULL';
    END IF;

    IF p_ttl_seconds IS NULL
       OR p_ttl_seconds < 0
       OR p_ttl_seconds = 'Infinity'::DOUBLE PRECISION
       OR p_ttl_seconds = 'NaN'::DOUBLE PRECISION THEN
        RAISE EXCEPTION 'Invalid TTL';
    END IF;

    IF p_etag IS NOT NULL AND length(p_etag) > 512 THEN
        RAISE EXCEPTION 'ETag exceeds maximum length';
    END IF;

    IF p_tags IS NULL THEN
        RAISE EXCEPTION 'Tags cannot be NULL';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_tags) AS t(tag)
        WHERE tag IS NULL
           OR length(btrim(tag)) = 0
           OR length(tag) > 256
    ) THEN
        RAISE EXCEPTION 'Invalid cache tag';
    END IF;

    v_directives := caching.parse_cache_control(
        COALESCE(p_cache_control, '')
    );

    v_ttl := p_ttl_seconds;

    IF v_directives ? 'max-age' THEN
        BEGIN
            v_ttl := (v_directives ->> 'max-age')::DOUBLE PRECISION;
        EXCEPTION WHEN OTHERS THEN
            RAISE EXCEPTION 'Invalid max-age directive';
        END;

        IF v_ttl < 0
           OR v_ttl = 'Infinity'::DOUBLE PRECISION
           OR v_ttl = 'NaN'::DOUBLE PRECISION THEN
            RAISE EXCEPTION 'Invalid max-age directive';
        END IF;
    END IF;

    -- no-store means the value must not be retained.
    IF v_directives ? 'no-store' THEN
        DELETE FROM caching.cache_entries
        WHERE cache_key = p_key;

        RETURN FALSE;
    END IF;

    IF v_ttl > 315360000 THEN
        RAISE EXCEPTION 'TTL exceeds maximum supported duration';
    END IF;

    v_expiration := clock_timestamp()
        + v_ttl * INTERVAL '1 second';

    -- Serialize capacity management and cache writes.
    PERFORM pg_advisory_xact_lock(73521001);

    SELECT max_entries
    INTO v_capacity
    FROM caching.cache_config
    WHERE config_id = 1;

    INSERT INTO caching.cache_entries (
        cache_key,
        cache_value,
        created_at,
        expires_at,
        last_accessed_at,
        cache_tags,
        no_cache,
        etag,
        cache_control
    )
    VALUES (
        p_key,
        p_value,
        clock_timestamp(),
        v_expiration,
        clock_timestamp(),
        p_tags,
        v_directives ? 'no-cache',
        p_etag,
        COALESCE(p_cache_control, '')
    )
    ON CONFLICT (cache_key)
    DO UPDATE SET
        cache_value = EXCLUDED.cache_value,
        created_at = EXCLUDED.created_at,
        expires_at = EXCLUDED.expires_at,
        last_accessed_at = EXCLUDED.last_accessed_at,
        cache_tags = EXCLUDED.cache_tags,
        no_cache = EXCLUDED.no_cache,
        etag = EXCLUDED.etag,
        cache_control = EXCLUDED.cache_control;

    UPDATE caching.cache_statistics
    SET writes = writes + 1
    WHERE stat_id = 1;

    -- Remove expired records first.
    WITH deleted AS (
        DELETE FROM caching.cache_entries
        WHERE expires_at <= clock_timestamp()
        RETURNING 1
    )
    SELECT count(*) INTO v_evicted FROM deleted;

    UPDATE caching.cache_statistics
    SET expirations = expirations + v_evicted
    WHERE stat_id = 1;

    -- Evict least recently accessed entries.
    WITH victims AS (
        SELECT cache_key
        FROM caching.cache_entries
        ORDER BY last_accessed_at ASC, cache_key ASC
        OFFSET v_capacity
    ),
    deleted AS (
        DELETE FROM caching.cache_entries e
        USING victims v
        WHERE e.cache_key = v.cache_key
        RETURNING 1
    )
    SELECT count(*) INTO v_evicted FROM deleted;

    UPDATE caching.cache_statistics
    SET evictions = evictions + v_evicted
    WHERE stat_id = 1;

    RETURN TRUE;
END;
$$;


-- Retrieve a valid cache entry.
CREATE OR REPLACE FUNCTION caching.cache_get(
    p_key TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_value JSONB;
    v_no_cache BOOLEAN;
    v_deleted INTEGER := 0;
BEGIN
    IF p_key IS NULL
       OR length(btrim(p_key)) = 0
       OR length(p_key) > 2048 THEN
        RAISE EXCEPTION 'Invalid cache key';
    END IF;

    -- Serialize reads of the same cache key.
    PERFORM pg_advisory_xact_lock(
        hashtextextended(p_key, 73521)
    );

    DELETE FROM caching.cache_entries
    WHERE cache_key = p_key
      AND expires_at <= clock_timestamp();

    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    IF v_deleted > 0 THEN
        UPDATE caching.cache_statistics
        SET expirations = expirations + v_deleted
        WHERE stat_id = 1;
    END IF;

    SELECT cache_value, no_cache
    INTO v_value, v_no_cache
    FROM caching.cache_entries
    WHERE cache_key = p_key
      AND expires_at > clock_timestamp()
    FOR UPDATE;

    IF NOT FOUND OR v_no_cache THEN
        UPDATE caching.cache_statistics
        SET misses = misses + 1
        WHERE stat_id = 1;

        RETURN NULL;
    END IF;

    UPDATE caching.cache_entries
    SET last_accessed_at = clock_timestamp()
    WHERE cache_key = p_key;

    UPDATE caching.cache_statistics
    SET hits = hits + 1
    WHERE stat_id = 1;

    RETURN v_value;
END;
$$;


-- Invalidate one cache key.
CREATE OR REPLACE FUNCTION caching.cache_invalidate(
    p_key TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER;
BEGIN
    IF p_key IS NULL OR length(btrim(p_key)) = 0 THEN
        RAISE EXCEPTION 'Invalid cache key';
    END IF;

    DELETE FROM caching.cache_entries
    WHERE cache_key = p_key;

    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    UPDATE caching.cache_statistics
    SET invalidations = invalidations + v_deleted
    WHERE stat_id = 1;

    RETURN v_deleted > 0;
END;
$$;


-- Invalidate every entry containing a specific tag.
CREATE OR REPLACE FUNCTION caching.cache_invalidate_tag(
    p_tag TEXT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER;
BEGIN
    IF p_tag IS NULL OR length(btrim(p_tag)) = 0 THEN
        RAISE EXCEPTION 'Invalid cache tag';
    END IF;

    DELETE FROM caching.cache_entries
    WHERE cache_tags @> ARRAY[p_tag]::TEXT[];

    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    UPDATE caching.cache_statistics
    SET invalidations = invalidations + v_deleted
    WHERE stat_id = 1;

    RETURN v_deleted;
END;
$$;


-- Clear the entire cache.
CREATE OR REPLACE FUNCTION caching.cache_invalidate_all()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER;
BEGIN
    DELETE FROM caching.cache_entries;

    GET DIAGNOSTICS v_deleted = ROW_COUNT;

    UPDATE caching.cache_statistics
    SET invalidations = invalidations + v_deleted
    WHERE stat_id = 1;

    RETURN v_deleted;
END;
$$;


-- Remove expired entries.
CREATE OR REPLACE FUNCTION caching.cache_cleanup()
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_deleted INTEGER;
BEGIN
    WITH deleted AS (
        DELETE FROM caching.cache_entries
        WHERE expires_at <= clock_timestamp()
        RETURNING 1
    )
    SELECT count(*) INTO v_deleted FROM deleted;

    UPDATE caching.cache_statistics
    SET expirations = expirations + v_deleted
    WHERE stat_id = 1;

    RETURN v_deleted;
END;
$$;


-- Change cache capacity.
CREATE OR REPLACE FUNCTION caching.cache_set_capacity(
    p_capacity INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_removed INTEGER;
BEGIN
    IF p_capacity IS NULL OR p_capacity < 1 THEN
        RAISE EXCEPTION 'Capacity must be positive';
    END IF;

    PERFORM pg_advisory_xact_lock(73521001);

    UPDATE caching.cache_config
    SET max_entries = p_capacity
    WHERE config_id = 1;

    WITH victims AS (
        SELECT cache_key
        FROM caching.cache_entries
        ORDER BY last_accessed_at ASC, cache_key ASC
        OFFSET p_capacity
    ),
    deleted AS (
        DELETE FROM caching.cache_entries e
        USING victims v
        WHERE e.cache_key = v.cache_key
        RETURNING 1
    )
    SELECT count(*) INTO v_removed FROM deleted;

    UPDATE caching.cache_statistics
    SET evictions = evictions + v_removed
    WHERE stat_id = 1;

    RETURN v_removed;
END;
$$;


-- Return cache statistics.
CREATE OR REPLACE FUNCTION caching.cache_stats()
RETURNS TABLE (
    hits BIGINT,
    misses BIGINT,
    writes BIGINT,
    evictions BIGINT,
    invalidations BIGINT,
    expirations BIGINT,
    entries BIGINT,
    capacity INTEGER,
    hit_rate NUMERIC
)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM caching.cache_cleanup();

    RETURN QUERY
    SELECT
        s.hits,
        s.misses,
        s.writes,
        s.evictions,
        s.invalidations,
        s.expirations,
        (
            SELECT count(*)::BIGINT
            FROM caching.cache_entries
        ),
        c.max_entries,
        CASE
            WHEN s.hits + s.misses = 0 THEN 0::NUMERIC
            ELSE round(
                s.hits::NUMERIC /
                (s.hits + s.misses)::NUMERIC,
                4
            )
        END
    FROM caching.cache_statistics s
    CROSS JOIN caching.cache_config c
    WHERE s.stat_id = 1
      AND c.config_id = 1;
END;
$$;

COMMIT;


-- ============================================================================
-- EXECUTABLE DEMONSTRATION
-- ============================================================================

-- Application caching.
SELECT caching.cache_put(
    'user:101',
    '{"id":101,"name":"Alice"}'::JSONB,
    120,
    ARRAY['users', 'profile'],
    '',
    NULL
);

SELECT caching.cache_get('user:101');


-- HTTP response caching.
SELECT caching.cache_put(
    'api:products',
    '[{"id":1,"name":"Laptop"}]'::JSONB,
    300,
    ARRAY['products'],
    'public, max-age=300',
    '"products-v1"'
);

SELECT caching.cache_get('api:products');


-- Browser static asset caching.
SELECT caching.cache_put(
    'browser:/assets/app.js',
    '{"content":"console.log(''Application loaded'');"}'::JSONB,
    3600,
    ARRAY['static-assets'],
    'public, max-age=3600',
    NULL
);

SELECT caching.cache_get('browser:/assets/app.js');


-- Tag-based invalidation.
SELECT caching.cache_invalidate_tag('products');

SELECT caching.cache_get('api:products');


-- no-store: do not retain sensitive data.
SELECT caching.cache_put(
    'private:session',
    '{"session":"sensitive-data"}'::JSONB,
    60,
    ARRAY['private'],
    'private, no-store',
    NULL
);


-- no-cache: stored, but cannot be used without revalidation.
SELECT caching.cache_put(
    'api:live',
    '{"status":"active"}'::JSONB,
    60,
    ARRAY['live'],
    'no-cache',
    '"live-v1"'
);

SELECT caching.cache_get('api:live');


-- Database cache statistics.
SELECT * FROM caching.cache_stats();

-- Change cache capacity.
-- SELECT caching.cache_set_capacity(500);

-- Clear the cache.
-- SELECT caching.cache_invalidate_all();

-- Remove expired records.
-- SELECT caching.cache_cleanup();
