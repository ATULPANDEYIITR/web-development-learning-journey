-- =========================================================
-- REST API DESIGN: POSTGRESQL RESOURCE MANAGEMENT
-- PostgreSQL 14+
--
-- Covers:
-- Resources, CRUD, HTTP methods, status codes,
-- pagination, filtering, sorting, versioning,
-- request auditing, and database integrity.
--
-- Execute:
-- psql -U postgres -d postgres -f rest_api.sql
-- =========================================================

BEGIN;

-- ---------------------------------------------------------
-- 1. Schema
-- ---------------------------------------------------------

CREATE SCHEMA IF NOT EXISTS rest_api;

SET search_path TO rest_api, public;

-- ---------------------------------------------------------
-- 2. Enumerated Domain Types
-- ---------------------------------------------------------

CREATE TYPE resource_state AS ENUM (
    'ACTIVE',
    'DELETED'
);

CREATE TYPE api_method AS ENUM (
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE'
);

CREATE TYPE api_request_state AS ENUM (
    'SUCCESS',
    'FAILED'
);

-- ---------------------------------------------------------
-- 3. Products: Primary REST Resource
-- ---------------------------------------------------------

CREATE TABLE products (

    product_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    name VARCHAR(120) NOT NULL,

    category VARCHAR(120) NOT NULL,

    price NUMERIC(14, 2) NOT NULL,

    stock INTEGER NOT NULL DEFAULT 0,

    state resource_state NOT NULL DEFAULT 'ACTIVE',

    version BIGINT NOT NULL DEFAULT 1,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT products_name_nonempty
        CHECK (length(trim(name)) > 0),

    CONSTRAINT products_category_nonempty
        CHECK (length(trim(category)) > 0),

    CONSTRAINT products_price_nonnegative
        CHECK (price >= 0),

    CONSTRAINT products_stock_nonnegative
        CHECK (stock >= 0),

    CONSTRAINT products_version_positive
        CHECK (version >= 1)
);

-- ---------------------------------------------------------
-- 4. API Clients
-- ---------------------------------------------------------

CREATE TABLE api_clients (

    client_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_name VARCHAR(150) NOT NULL UNIQUE,

    role_name VARCHAR(50) NOT NULL,

    active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_client_role
        CHECK (
            role_name IN (
                'ADMIN',
                'PRODUCT_MANAGER',
                'READ_ONLY'
            )
        )
);

-- ---------------------------------------------------------
-- 5. API Request Audit
-- ---------------------------------------------------------

CREATE TABLE api_requests (

    request_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    client_id BIGINT REFERENCES api_clients(client_id),

    method api_method NOT NULL,

    resource_name VARCHAR(100) NOT NULL,

    resource_id UUID,

    http_status INTEGER NOT NULL,

    state api_request_state NOT NULL,

    response_message TEXT,

    requested_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_http_status
        CHECK (http_status BETWEEN 100 AND 599),

    CONSTRAINT valid_resource_name
        CHECK (length(trim(resource_name)) > 0)
);

-- ---------------------------------------------------------
-- 6. Resource Change History
-- ---------------------------------------------------------

CREATE TABLE product_history (

    history_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    product_id UUID NOT NULL,

    operation api_method NOT NULL,

    old_version BIGINT,

    new_version BIGINT,

    old_state resource_state,

    new_state resource_state,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT valid_history_versions
        CHECK (
            old_version IS NULL
            OR new_version IS NULL
            OR new_version > old_version
        )
);

-- ---------------------------------------------------------
-- 7. Indexes
-- ---------------------------------------------------------

CREATE INDEX idx_products_active_category
    ON products(category, product_id)
    WHERE state = 'ACTIVE';

CREATE INDEX idx_products_active_price
    ON products(price, product_id)
    WHERE state = 'ACTIVE';

CREATE INDEX idx_products_active_created
    ON products(created_at DESC, product_id)
    WHERE state = 'ACTIVE';

CREATE INDEX idx_products_active_name
    ON products(name, product_id)
    WHERE state = 'ACTIVE';

CREATE INDEX idx_api_requests_client_date
    ON api_requests(client_id, requested_at DESC);

CREATE INDEX idx_api_requests_status
    ON api_requests(http_status, requested_at DESC);

CREATE INDEX idx_product_history_product
    ON product_history(product_id, changed_at DESC);

-- ---------------------------------------------------------
-- 8. Updated Timestamp Trigger
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION update_product_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    NEW.updated_at := CURRENT_TIMESTAMP;

    IF TG_OP = 'UPDATE' THEN
        NEW.version := OLD.version + 1;
    END IF;

    RETURN NEW;

END;
$$;

CREATE TRIGGER trg_product_timestamp
BEFORE UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION update_product_timestamp();

-- ---------------------------------------------------------
-- 9. Resource History Trigger
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION record_product_history()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF TG_OP = 'INSERT' THEN

        INSERT INTO product_history (
            product_id,
            operation,
            old_version,
            new_version,
            old_state,
            new_state
        )
        VALUES (
            NEW.product_id,
            'POST',
            NULL,
            NEW.version,
            NULL,
            NEW.state
        );

        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN

        INSERT INTO product_history (
            product_id,
            operation,
            old_version,
            new_version,
            old_state,
            new_state
        )
        VALUES (
            NEW.product_id,
            'PATCH',
            OLD.version,
            NEW.version,
            OLD.state,
            NEW.state
        );

        RETURN NEW;
    END IF;

    RETURN NULL;

END;
$$;

CREATE TRIGGER trg_product_history
AFTER INSERT OR UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION record_product_history();

-- ---------------------------------------------------------
-- 10. Client Authorization Function
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION client_can_write(
    p_client_id BIGINT
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM api_clients
        WHERE client_id = p_client_id
          AND active = TRUE
          AND role_name IN ('ADMIN', 'PRODUCT_MANAGER')
    );
$$;

-- ---------------------------------------------------------
-- 11. CREATE Resource Function
-- HTTP POST -> 201 Created
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION create_product(
    p_client_id BIGINT,
    p_name VARCHAR,
    p_category VARCHAR,
    p_price NUMERIC,
    p_stock INTEGER
)
RETURNS TABLE (
    http_status INTEGER,
    product_identifier UUID,
    response_message TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_product_id UUID;
BEGIN

    IF NOT client_can_write(p_client_id) THEN

        RETURN QUERY
        SELECT
            403,
            NULL::UUID,
            'Client is not authorized to create products';

        RETURN;
    END IF;

    IF
        p_name IS NULL
        OR length(trim(p_name)) = 0
        OR length(trim(p_name)) > 120
        OR p_category IS NULL
        OR length(trim(p_category)) = 0
        OR length(trim(p_category)) > 120
        OR p_price IS NULL
        OR p_price < 0
        OR p_stock IS NULL
        OR p_stock < 0
    THEN

        RETURN QUERY
        SELECT
            422,
            NULL::UUID,
            'Product validation failed';

        RETURN;
    END IF;

    INSERT INTO products (
        name,
        category,
        price,
        stock
    )
    VALUES (
        trim(p_name),
        trim(p_category),
        p_price,
        p_stock
    )
    RETURNING product_id INTO v_product_id;

    INSERT INTO api_requests (
        client_id,
        method,
        resource_name,
        resource_id,
        http_status,
        state,
        response_message
    )
    VALUES (
        p_client_id,
        'POST',
        'products',
        v_product_id,
        201,
        'SUCCESS',
        'Product created'
    );

    RETURN QUERY
    SELECT
        201,
        v_product_id,
        'Product created';

END;
$$;

-- ---------------------------------------------------------
-- 12. READ Resource Function
-- HTTP GET -> 200 or 404
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION get_product(
    p_product_id UUID
)
RETURNS TABLE (
    http_status INTEGER,
    product_data JSONB
)
LANGUAGE plpgsql
AS $$
BEGIN

    IF EXISTS (
        SELECT 1
        FROM products
        WHERE product_id = p_product_id
          AND state = 'ACTIVE'
    ) THEN

        RETURN QUERY
        SELECT
            200,
            to_jsonb(p)
        FROM products p
        WHERE p.product_id = p_product_id
          AND p.state = 'ACTIVE';

    ELSE

        RETURN QUERY
        SELECT
            404,
            NULL::JSONB;

    END IF;

END;
$$;

-- ---------------------------------------------------------
-- 13. PUT Resource Replacement
-- HTTP PUT -> 200, 403, 404, 409, or 422
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION replace_product(
    p_client_id BIGINT,
    p_product_id UUID,
    p_expected_version BIGINT,
    p_name VARCHAR,
    p_category VARCHAR,
    p_price NUMERIC,
    p_stock INTEGER
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INTEGER;
    v_version BIGINT;
BEGIN

    IF NOT client_can_write(p_client_id) THEN
        RETURN 403;
    END IF;

    IF
        p_name IS NULL
        OR length(trim(p_name)) = 0
        OR length(trim(p_name)) > 120
        OR p_category IS NULL
        OR length(trim(p_category)) = 0
        OR length(trim(p_category)) > 120
        OR p_price IS NULL
        OR p_price < 0
        OR p_stock IS NULL
        OR p_stock < 0
    THEN
        RETURN 422;
    END IF;

    SELECT version
    INTO v_version
    FROM products
    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN 404;
    END IF;

    IF v_version <> p_expected_version THEN
        RETURN 409;
    END IF;

    UPDATE products
    SET
        name = trim(p_name),
        category = trim(p_category),
        price = p_price,
        stock = p_stock
    WHERE product_id = p_product_id
      AND state = 'ACTIVE';

    GET DIAGNOSTICS v_count = ROW_COUNT;

    IF v_count = 0 THEN
        RETURN 404;
    END IF;

    INSERT INTO api_requests (
        client_id,
        method,
        resource_name,
        resource_id,
        http_status,
        state,
        response_message
    )
    VALUES (
        p_client_id,
        'PUT',
        'products',
        p_product_id,
        200,
        'SUCCESS',
        'Product replaced'
    );

    RETURN 200;

END;
$$;

-- ---------------------------------------------------------
-- 14. PATCH Resource Function
-- HTTP PATCH -> 200, 403, 404, 409, or 422
-- NULL means that a field is not being changed.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION patch_product(
    p_client_id BIGINT,
    p_product_id UUID,
    p_expected_version BIGINT,
    p_name VARCHAR DEFAULT NULL,
    p_category VARCHAR DEFAULT NULL,
    p_price NUMERIC DEFAULT NULL,
    p_stock INTEGER DEFAULT NULL
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_version BIGINT;
BEGIN

    IF NOT client_can_write(p_client_id) THEN
        RETURN 403;
    END IF;

    IF
        p_name IS NULL
        AND p_category IS NULL
        AND p_price IS NULL
        AND p_stock IS NULL
    THEN
        RETURN 400;
    END IF;

    IF
        (p_name IS NOT NULL AND
            (length(trim(p_name)) = 0 OR length(trim(p_name)) > 120))
        OR
        (p_category IS NOT NULL AND
            (length(trim(p_category)) = 0 OR length(trim(p_category)) > 120))
        OR
        (p_price IS NOT NULL AND p_price < 0)
        OR
        (p_stock IS NOT NULL AND p_stock < 0)
    THEN
        RETURN 422;
    END IF;

    SELECT version
    INTO v_version
    FROM products
    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN 404;
    END IF;

    IF v_version <> p_expected_version THEN
        RETURN 409;
    END IF;

    UPDATE products
    SET
        name = COALESCE(trim(p_name), name),
        category = COALESCE(trim(p_category), category),
        price = COALESCE(p_price, price),
        stock = COALESCE(p_stock, stock)
    WHERE product_id = p_product_id
      AND state = 'ACTIVE';

    INSERT INTO api_requests (
        client_id,
        method,
        resource_name,
        resource_id,
        http_status,
        state,
        response_message
    )
    VALUES (
        p_client_id,
        'PATCH',
        'products',
        p_product_id,
        200,
        'SUCCESS',
        'Product partially updated'
    );

    RETURN 200;

END;
$$;

-- ---------------------------------------------------------
-- 15. DELETE Resource Function
-- Soft deletion preserves audit history.
-- HTTP DELETE -> 204
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION delete_product(
    p_client_id BIGINT,
    p_product_id UUID,
    p_expected_version BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_version BIGINT;
BEGIN

    IF NOT client_can_write(p_client_id) THEN
        RETURN 403;
    END IF;

    SELECT version
    INTO v_version
    FROM products
    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN 404;
    END IF;

    IF v_version <> p_expected_version THEN
        RETURN 409;
    END IF;

    UPDATE products
    SET state = 'DELETED'
    WHERE product_id = p_product_id
      AND state = 'ACTIVE';

    INSERT INTO api_requests (
        client_id,
        method,
        resource_name,
        resource_id,
        http_status,
        state,
        response_message
    )
    VALUES (
        p_client_id,
        'DELETE',
        'products',
        p_product_id,
        204,
        'SUCCESS',
        'Product deleted'
    );

    RETURN 204;

END;
$$;

-- ---------------------------------------------------------
-- 16. Pagination, Filtering, and Sorting Function
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION list_products(
    p_page INTEGER DEFAULT 1,
    p_page_size INTEGER DEFAULT 10,
    p_category VARCHAR DEFAULT NULL,
    p_search VARCHAR DEFAULT NULL,
    p_min_price NUMERIC DEFAULT NULL,
    p_max_price NUMERIC DEFAULT NULL,
    p_sort_by VARCHAR DEFAULT 'created_at',
    p_sort_order VARCHAR DEFAULT 'desc'
)
RETURNS TABLE (
    product_identifier UUID,
    product_name VARCHAR,
    product_category VARCHAR,
    product_price NUMERIC,
    product_stock INTEGER,
    total_items BIGINT,
    total_pages BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_offset BIGINT;
BEGIN

    IF p_page < 1 OR p_page_size < 1 OR p_page_size > 100 THEN
        RAISE EXCEPTION 'Invalid pagination parameters'
            USING ERRCODE = '22023';
    END IF;

    IF
        p_min_price IS NOT NULL AND p_min_price < 0
        OR p_max_price IS NOT NULL AND p_max_price < 0
    THEN
        RAISE EXCEPTION 'Price filters cannot be negative'
            USING ERRCODE = '22023';
    END IF;

    IF
        p_min_price IS NOT NULL
        AND p_max_price IS NOT NULL
        AND p_min_price > p_max_price
    THEN
        RAISE EXCEPTION 'Minimum price exceeds maximum price'
            USING ERRCODE = '22023';
    END IF;

    IF p_sort_by NOT IN (
        'name',
        'category',
        'price',
        'stock',
        'created_at'
    ) THEN
        RAISE EXCEPTION 'Unsupported sorting field'
            USING ERRCODE = '22023';
    END IF;

    IF p_sort_order NOT IN ('asc', 'desc') THEN
        RAISE EXCEPTION 'Invalid sorting direction'
            USING ERRCODE = '22023';
    END IF;

    v_offset := (p_page::BIGINT - 1) * p_page_size;

    RETURN QUERY

    WITH filtered AS MATERIALIZED (

        SELECT p.*
        FROM products p

        WHERE p.state = 'ACTIVE'

          AND (
              p_category IS NULL
              OR lower(p.category) = lower(p_category)
          )

          AND (
              p_search IS NULL
              OR p.name ILIKE '%' || p_search || '%'
              OR p.category ILIKE '%' || p_search || '%'
          )

          AND (
              p_min_price IS NULL
              OR p.price >= p_min_price
          )

          AND (
              p_max_price IS NULL
              OR p.price <= p_max_price
          )
    ),

    counted AS (

        SELECT COUNT(*) AS total
        FROM filtered
    ),

    ordered AS (

        SELECT f.*
        FROM filtered f

        ORDER BY
            CASE WHEN p_sort_by = 'name'
                AND p_sort_order = 'asc' THEN f.name END ASC,

            CASE WHEN p_sort_by = 'name'
                AND p_sort_order = 'desc' THEN f.name END DESC,

            CASE WHEN p_sort_by = 'category'
                AND p_sort_order = 'asc' THEN f.category END ASC,

            CASE WHEN p_sort_by = 'category'
                AND p_sort_order = 'desc' THEN f.category END DESC,

            CASE WHEN p_sort_by = 'price'
                AND p_sort_order = 'asc' THEN f.price END ASC,

            CASE WHEN p_sort_by = 'price'
                AND p_sort_order = 'desc' THEN f.price END DESC,

            CASE WHEN p_sort_by = 'stock'
                AND p_sort_order = 'asc' THEN f.stock END ASC,

            CASE WHEN p_sort_by = 'stock'
                AND p_sort_order = 'desc' THEN f.stock END DESC,

            CASE WHEN p_sort_by = 'created_at'
                AND p_sort_order = 'asc' THEN f.created_at END ASC,

            CASE WHEN p_sort_by = 'created_at'
                AND p_sort_order = 'desc' THEN f.created_at END DESC,

            f.product_id ASC
    )

    SELECT
        o.product_id,
        o.name,
        o.category,
        o.price,
        o.stock,
        c.total,
        (c.total + p_page_size - 1) / p_page_size

    FROM counted c

    LEFT JOIN ordered o ON TRUE

    ORDER BY
        CASE WHEN o.product_id IS NOT NULL THEN 0 ELSE 1 END,
        o.product_id

    OFFSET v_offset
    LIMIT p_page_size;

END;
$$;

-- ---------------------------------------------------------
-- 17. API Reporting View
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW api_usage_report AS

SELECT

    method,

    http_status,

    state,

    COUNT(*) AS request_count,

    MIN(requested_at) AS first_request,

    MAX(requested_at) AS last_request

FROM api_requests

GROUP BY
    method,
    http_status,
    state;

-- ---------------------------------------------------------
-- 18. Resource Statistics View
-- ---------------------------------------------------------

CREATE OR REPLACE VIEW product_statistics AS

SELECT

    category,

    COUNT(*) AS product_count,

    SUM(stock) AS total_stock,

    ROUND(AVG(price), 2) AS average_price,

    ROUND(SUM(price * stock), 2) AS inventory_value

FROM products

WHERE state = 'ACTIVE'

GROUP BY category;

-- ---------------------------------------------------------
-- 19. Sample API Clients
-- ---------------------------------------------------------

INSERT INTO api_clients (
    client_name,
    role_name
)
VALUES
    ('Enterprise Administrator', 'ADMIN'),
    ('Product Management Service', 'PRODUCT_MANAGER'),
    ('Reporting Service', 'READ_ONLY');

-- ---------------------------------------------------------
-- 20. Sample Products
-- ---------------------------------------------------------

INSERT INTO products (
    name,
    category,
    price,
    stock
)
VALUES
    ('Enterprise Server', 'Hardware', 125000.00, 8),
    ('Security Appliance', 'Security', 85000.00, 15),
    ('Cloud Monitoring License', 'Software', 15000.00, 50),
    ('Network Router', 'Hardware', 25000.00, 30),
    ('Endpoint Protection License', 'Security', 12000.00, 100);

-- ---------------------------------------------------------
-- 21. Successful CREATE Request
-- ---------------------------------------------------------

SELECT *
FROM create_product(
    1,
    'Database Security Platform',
    'Software',
    95000.00,
    20
);

-- ---------------------------------------------------------
-- 22. Unauthorized CREATE Request
-- ---------------------------------------------------------

SELECT *
FROM create_product(
    3,
    'Unauthorized Product',
    'Software',
    10000.00,
    5
);

-- ---------------------------------------------------------
-- 23. Validation Failure Demonstration
-- ---------------------------------------------------------

SELECT *
FROM create_product(
    1,
    'Invalid Product',
    'Hardware',
    -500.00,
    10
);

-- ---------------------------------------------------------
-- 24. Resource Retrieval
-- ---------------------------------------------------------

SELECT *
FROM get_product(
    (
        SELECT product_id
        FROM products
        WHERE name = 'Enterprise Server'
        LIMIT 1
    )
);

-- ---------------------------------------------------------
-- 25. PATCH Demonstration
-- ---------------------------------------------------------

SELECT patch_product(
    1,
    (
        SELECT product_id
        FROM products
        WHERE name = 'Enterprise Server'
        LIMIT 1
    ),
    1,
    p_stock => 25
);

-- ---------------------------------------------------------
-- 26. PUT Demonstration
-- ---------------------------------------------------------

SELECT replace_product(
    1,
    (
        SELECT product_id
        FROM products
        WHERE name = 'Security Appliance'
        LIMIT 1
    ),
    1,
    'Security Appliance Pro',
    'Security',
    99000.00,
    20
);

-- ---------------------------------------------------------
-- 27. Stale Version Conflict
-- ---------------------------------------------------------

SELECT patch_product(
    1,
    (
        SELECT product_id
        FROM products
        WHERE name = 'Enterprise Server'
        LIMIT 1
    ),
    1,
    p_stock => 40
);

-- ---------------------------------------------------------
-- 28. Pagination and Filtering
-- ---------------------------------------------------------

SELECT *
FROM list_products(
    p_page => 1,
    p_page_size => 3,
    p_category => 'Hardware',
    p_min_price => 10000,
    p_max_price => 200000,
    p_sort_by => 'price',
    p_sort_order => 'asc'
);

-- ---------------------------------------------------------
-- 29. Text Search
-- ---------------------------------------------------------

SELECT *
FROM list_products(
    p_page => 1,
    p_page_size => 10,
    p_search => 'Security',
    p_sort_by => 'name',
    p_sort_order => 'asc'
);

-- ---------------------------------------------------------
-- 30. Empty Pagination Result
-- ---------------------------------------------------------

SELECT *
FROM list_products(
    p_page => 99,
    p_page_size => 10,
    p_sort_by => 'price'
);

-- ---------------------------------------------------------
-- 31. Aggregation and Reporting
-- ---------------------------------------------------------

SELECT *
FROM product_statistics
ORDER BY category;

SELECT
    category,
    COUNT(*) AS products,
    SUM(stock) AS units_available
FROM products
WHERE state = 'ACTIVE'
GROUP BY category
HAVING SUM(stock) > 10
ORDER BY units_available DESC;

-- ---------------------------------------------------------
-- 32. API Usage Reporting
-- ---------------------------------------------------------

SELECT *
FROM api_usage_report
ORDER BY request_count DESC;

-- ---------------------------------------------------------
-- 33. History Retrieval
-- ---------------------------------------------------------

SELECT
    product_id,
    operation,
    old_version,
    new_version,
    old_state,
    new_state,
    changed_at
FROM product_history
ORDER BY changed_at DESC;

-- ---------------------------------------------------------
-- 34. Workflow Eligibility Query
-- ---------------------------------------------------------

SELECT

    p.product_id,

    p.name,

    p.version,

    p.state,

    c.client_name,

    c.role_name,

    CASE

        WHEN p.state <> 'ACTIVE'
            THEN 'NOT_ELIGIBLE'

        WHEN c.active = FALSE
            THEN 'NOT_ELIGIBLE'

        WHEN c.role_name NOT IN ('ADMIN', 'PRODUCT_MANAGER')
            THEN 'READ_ONLY'

        ELSE 'WRITE_ELIGIBLE'

    END AS resource_access

FROM products p

CROSS JOIN api_clients c

ORDER BY p.name, c.client_id;

-- ---------------------------------------------------------
-- 35. Transactional DELETE Demonstration
-- ---------------------------------------------------------

BEGIN;

SELECT delete_product(
    1,
    (
        SELECT product_id
        FROM products
        WHERE name = 'Network Router'
        LIMIT 1
    ),
    1
);

-- Inspect the transaction before committing.
SELECT
    product_id,
    name,
    state,
    version
FROM products
WHERE name = 'Network Router';

COMMIT;

-- ---------------------------------------------------------
-- 36. API Request Retrieval
-- ---------------------------------------------------------

SELECT

    request_id,

    client_id,

    method,

    resource_name,

    resource_id,

    http_status,

    state,

    response_message,

    requested_at

FROM api_requests

ORDER BY requested_at DESC;

-- ---------------------------------------------------------
-- 37. Integrity and Validation Checks
-- ---------------------------------------------------------

SELECT
    COUNT(*) AS invalid_price_records
FROM products
WHERE price < 0;

SELECT
    COUNT(*) AS invalid_stock_records
FROM products
WHERE stock < 0;

SELECT
    COUNT(*) AS invalid_versions
FROM products
WHERE version < 1;

SELECT
    COUNT(*) AS deleted_resources
FROM products
WHERE state = 'DELETED';

-- ---------------------------------------------------------
-- 38. Query Plan Inspection
-- ---------------------------------------------------------

EXPLAIN
SELECT
    product_id,
    name,
    category,
    price
FROM products
WHERE state = 'ACTIVE'
  AND category = 'Hardware'
ORDER BY price, product_id
LIMIT 10;

COMMIT;
