-- ============================================================
-- REST API DESIGN: POSTGRESQL RESOURCE MANAGEMENT
-- ============================================================
--
-- Features:
-- Resource modeling, CRUD, HTTP method semantics,
-- status codes, pagination, filtering, sorting,
-- validation, concurrency, and API audit records.
--
-- Compatible with PostgreSQL 15+
-- ============================================================

BEGIN;

CREATE SCHEMA IF NOT EXISTS rest_api;

SET search_path TO rest_api, public;

-- ============================================================
-- 1. DOMAIN TYPES
-- ============================================================

CREATE TYPE resource_state AS ENUM (
    'ACTIVE',
    'ARCHIVED',
    'DELETED'
);

CREATE TYPE api_operation AS ENUM (
    'GET',
    'POST',
    'PUT',
    'PATCH',
    'DELETE'
);

CREATE TYPE api_outcome AS ENUM (
    'SUCCESS',
    'CLIENT_ERROR',
    'SERVER_ERROR'
);

-- ============================================================
-- 2. USERS
-- ============================================================

CREATE TABLE api_users (
    user_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    username VARCHAR(80) NOT NULL UNIQUE,

    role VARCHAR(30) NOT NULL
        CHECK (
            role IN ('ADMIN', 'EDITOR', 'VIEWER')
        ),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================
-- 3. RESOURCE TABLE
-- ============================================================

CREATE TABLE products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    name VARCHAR(120) NOT NULL
        CHECK (LENGTH(TRIM(name)) > 0),

    category VARCHAR(80) NOT NULL
        CHECK (LENGTH(TRIM(category)) > 0),

    price NUMERIC(12, 2) NOT NULL
        CHECK (price >= 0),

    stock INTEGER NOT NULL
        CHECK (stock >= 0),

    state resource_state NOT NULL DEFAULT 'ACTIVE',

    version BIGINT NOT NULL DEFAULT 1
        CHECK (version > 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    deleted_at TIMESTAMPTZ
);

-- ============================================================
-- 4. INDEXES
-- ============================================================

-- Supports collection retrieval of active products.
CREATE INDEX idx_products_active_id
ON products(product_id)
WHERE state = 'ACTIVE';

-- Supports category filtering and price sorting.
CREATE INDEX idx_products_category_price
ON products(category, price, product_id)
WHERE state = 'ACTIVE';

-- Supports name-based sorting.
CREATE INDEX idx_products_name
ON products(name, product_id)
WHERE state = 'ACTIVE';

-- Supports price-range filtering.
CREATE INDEX idx_products_price
ON products(price, product_id)
WHERE state = 'ACTIVE';

-- Supports recently updated resource queries.
CREATE INDEX idx_products_updated
ON products(updated_at DESC, product_id DESC);

-- ============================================================
-- 5. AUTOMATIC RESOURCE VERSIONING
-- ============================================================

CREATE OR REPLACE FUNCTION maintain_product_metadata()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN

        NEW.created_at := OLD.created_at;

        NEW.updated_at := NOW();

        NEW.version := OLD.version + 1;

        IF NEW.state = 'DELETED' AND
           OLD.state <> 'DELETED' THEN
            NEW.deleted_at := NOW();
        END IF;

        IF NEW.state <> 'DELETED' THEN
            NEW.deleted_at := NULL;
        END IF;

    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_product_metadata
BEFORE UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION maintain_product_metadata();

-- ============================================================
-- 6. RESOURCE CHANGE AUDIT
-- ============================================================

CREATE TABLE product_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    product_id BIGINT NOT NULL,

    operation VARCHAR(10) NOT NULL
        CHECK (
            operation IN ('INSERT', 'UPDATE', 'DELETE')
        ),

    previous_data JSONB,

    new_data JSONB,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_product_audit_resource
ON product_audit(product_id, changed_at DESC);

CREATE OR REPLACE FUNCTION audit_product_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN

    IF TG_OP = 'INSERT' THEN

        INSERT INTO product_audit (
            product_id,
            operation,
            new_data
        )
        VALUES (
            NEW.product_id,
            'INSERT',
            TO_JSONB(NEW)
        );

        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN

        INSERT INTO product_audit (
            product_id,
            operation,
            previous_data,
            new_data
        )
        VALUES (
            NEW.product_id,
            'UPDATE',
            TO_JSONB(OLD),
            TO_JSONB(NEW)
        );

        RETURN NEW;

    ELSE

        INSERT INTO product_audit (
            product_id,
            operation,
            previous_data
        )
        VALUES (
            OLD.product_id,
            'DELETE',
            TO_JSONB(OLD)
        );

        RETURN OLD;

    END IF;

END;
$$;

CREATE TRIGGER trg_product_audit
AFTER INSERT OR UPDATE OR DELETE ON products
FOR EACH ROW
EXECUTE FUNCTION audit_product_changes();

-- ============================================================
-- 7. API REQUEST LOG
-- ============================================================

CREATE TABLE api_request_logs (
    request_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id BIGINT REFERENCES api_users(user_id),

    operation api_operation NOT NULL,

    resource_path TEXT NOT NULL,

    http_status SMALLINT NOT NULL
        CHECK (http_status BETWEEN 100 AND 599),

    outcome api_outcome NOT NULL,

    response_time_ms INTEGER
        CHECK (response_time_ms >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_api_logs_created
ON api_request_logs(created_at DESC);

CREATE INDEX idx_api_logs_status
ON api_request_logs(http_status, created_at DESC);

-- ============================================================
-- 8. API STATUS CODE MAPPING
-- ============================================================

CREATE TABLE http_status_reference (
    status_code SMALLINT PRIMARY KEY
        CHECK (status_code BETWEEN 100 AND 599),

    status_name VARCHAR(80) NOT NULL,

    description TEXT NOT NULL
);

INSERT INTO http_status_reference VALUES
(200, 'OK', 'Successful resource retrieval or update.'),
(201, 'Created', 'A new resource has been created.'),
(204, 'No Content', 'Request succeeded without a response body.'),
(400, 'Bad Request', 'Invalid request syntax or parameters.'),
(401, 'Unauthorized', 'Authentication is required.'),
(403, 'Forbidden', 'Authenticated user lacks permission.'),
(404, 'Not Found', 'Requested resource does not exist.'),
(405, 'Method Not Allowed', 'HTTP method is unsupported for the resource.'),
(409, 'Conflict', 'Request conflicts with current resource state.'),
(412, 'Precondition Failed', 'A conditional request precondition failed.'),
(422, 'Unprocessable Entity', 'Request representation violates validation rules.'),
(429, 'Too Many Requests', 'Request rate limit exceeded.'),
(500, 'Internal Server Error', 'Unexpected server-side failure.'),
(503, 'Service Unavailable', 'Service cannot currently process the request.');

-- ============================================================
-- 9. API PERMISSION FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION can_perform_operation(
    p_user_id BIGINT,
    p_operation api_operation
)
RETURNS BOOLEAN
LANGUAGE SQL
STABLE
AS $$
    SELECT CASE
        WHEN role = 'ADMIN' THEN TRUE

        WHEN role = 'EDITOR' THEN
            p_operation IN (
                'GET', 'POST', 'PUT', 'PATCH', 'DELETE'
            )

        WHEN role = 'VIEWER' THEN
            p_operation = 'GET'

        ELSE FALSE
    END
    FROM api_users
    WHERE user_id = p_user_id;
$$;

-- ============================================================
-- 10. RESOURCE RETRIEVAL FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION get_product(
    p_product_id BIGINT
)
RETURNS SETOF products
LANGUAGE SQL
STABLE
AS $$
    SELECT *
    FROM products
    WHERE product_id = p_product_id
      AND state = 'ACTIVE';
$$;

-- ============================================================
-- 11. CREATE RESOURCE FUNCTION
-- ============================================================

CREATE OR REPLACE FUNCTION create_product(
    p_name VARCHAR,
    p_category VARCHAR,
    p_price NUMERIC,
    p_stock INTEGER
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_id BIGINT;
BEGIN

    IF p_name IS NULL OR LENGTH(TRIM(p_name)) = 0 THEN
        RAISE EXCEPTION 'Product name is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_category IS NULL OR LENGTH(TRIM(p_category)) = 0 THEN
        RAISE EXCEPTION 'Category is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'Invalid product price.'
            USING ERRCODE = '22023';
    END IF;

    IF p_stock IS NULL OR p_stock < 0 THEN
        RAISE EXCEPTION 'Invalid product stock.'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO products (
        name,
        category,
        price,
        stock
    )
    VALUES (
        TRIM(p_name),
        TRIM(p_category),
        p_price,
        p_stock
    )
    RETURNING product_id INTO v_id;

    RETURN v_id;
END;
$$;

-- ============================================================
-- 12. PUT SEMANTICS: COMPLETE REPLACEMENT
-- ============================================================

CREATE OR REPLACE FUNCTION replace_product(
    p_product_id BIGINT,
    p_name VARCHAR,
    p_category VARCHAR,
    p_price NUMERIC,
    p_stock INTEGER,
    p_expected_version BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_version BIGINT;
BEGIN

    IF p_name IS NULL OR LENGTH(TRIM(p_name)) = 0
       OR p_category IS NULL
       OR LENGTH(TRIM(p_category)) = 0
       OR p_price IS NULL OR p_price < 0
       OR p_stock IS NULL OR p_stock < 0 THEN

        RAISE EXCEPTION 'Invalid complete resource representation.'
            USING ERRCODE = '22023';
    END IF;

    UPDATE products
    SET
        name = TRIM(p_name),
        category = TRIM(p_category),
        price = p_price,
        stock = p_stock
    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
      AND (
          p_expected_version IS NULL
          OR version = p_expected_version
      )
    RETURNING version INTO v_version;

    IF NOT FOUND THEN

        IF EXISTS (
            SELECT 1
            FROM products
            WHERE product_id = p_product_id
              AND state = 'ACTIVE'
        ) THEN
            RAISE EXCEPTION 'Resource version conflict.'
                USING ERRCODE = '40001';
        END IF;

        RAISE EXCEPTION 'Product not found.'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN v_version;
END;
$$;

-- ============================================================
-- 13. PATCH SEMANTICS: PARTIAL UPDATE
-- ============================================================

CREATE OR REPLACE FUNCTION patch_product(
    p_product_id BIGINT,
    p_changes JSONB,
    p_expected_version BIGINT DEFAULT NULL
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_version BIGINT;
BEGIN

    IF p_changes IS NULL
       OR JSONB_TYPEOF(p_changes) <> 'object'
       OR p_changes = '{}'::JSONB THEN

        RAISE EXCEPTION 'PATCH requires a non-empty JSON object.'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM JSONB_OBJECT_KEYS(p_changes) AS key_name
        WHERE key_name NOT IN (
            'name', 'category', 'price', 'stock'
        )
    ) THEN

        RAISE EXCEPTION 'Unsupported PATCH property.'
            USING ERRCODE = '22023';
    END IF;

    UPDATE products
    SET
        name = CASE
            WHEN p_changes ? 'name'
            THEN p_changes ->> 'name'
            ELSE name
        END,

        category = CASE
            WHEN p_changes ? 'category'
            THEN p_changes ->> 'category'
            ELSE category
        END,

        price = CASE
            WHEN p_changes ? 'price'
            THEN (p_changes ->> 'price')::NUMERIC
            ELSE price
        END,

        stock = CASE
            WHEN p_changes ? 'stock'
            THEN (p_changes ->> 'stock')::INTEGER
            ELSE stock
        END

    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
      AND (
          p_expected_version IS NULL
          OR version = p_expected_version
      )

    RETURNING version INTO v_version;

    IF NOT FOUND THEN

        IF EXISTS (
            SELECT 1
            FROM products
            WHERE product_id = p_product_id
              AND state = 'ACTIVE'
        ) THEN
            RAISE EXCEPTION 'Resource version conflict.'
                USING ERRCODE = '40001';
        END IF;

        RAISE EXCEPTION 'Product not found.'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN v_version;
END;
$$;

-- ============================================================
-- 14. DELETE SEMANTICS: SOFT DELETE
-- ============================================================

CREATE OR REPLACE FUNCTION delete_product(
    p_product_id BIGINT,
    p_expected_version BIGINT DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
BEGIN

    UPDATE products
    SET state = 'DELETED'
    WHERE product_id = p_product_id
      AND state = 'ACTIVE'
      AND (
          p_expected_version IS NULL
          OR version = p_expected_version
      );

    IF NOT FOUND THEN

        IF EXISTS (
            SELECT 1
            FROM products
            WHERE product_id = p_product_id
              AND state = 'ACTIVE'
        ) THEN
            RAISE EXCEPTION 'Resource version conflict.'
                USING ERRCODE = '40001';
        END IF;

        RAISE EXCEPTION 'Product not found.'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN TRUE;
END;
$$;

-- ============================================================
-- 15. PAGINATION, FILTERING, AND SORTING
-- ============================================================

CREATE OR REPLACE FUNCTION search_products(
    p_page INTEGER DEFAULT 1,
    p_limit INTEGER DEFAULT 10,
    p_category TEXT DEFAULT NULL,
    p_min_price NUMERIC DEFAULT NULL,
    p_max_price NUMERIC DEFAULT NULL,
    p_sort_by TEXT DEFAULT 'product_id',
    p_sort_order TEXT DEFAULT 'ASC'
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_total BIGINT;
    v_pages BIGINT;
    v_offset BIGINT;
    v_data JSONB;
BEGIN

    IF p_page < 1 OR p_limit < 1 OR p_limit > 100 THEN
        RAISE EXCEPTION 'Invalid pagination parameters.'
            USING ERRCODE = '22023';
    END IF;

    IF p_min_price IS NOT NULL AND p_min_price < 0 THEN
        RAISE EXCEPTION 'Minimum price cannot be negative.'
            USING ERRCODE = '22023';
    END IF;

    IF p_max_price IS NOT NULL AND p_max_price < 0 THEN
        RAISE EXCEPTION 'Maximum price cannot be negative.'
            USING ERRCODE = '22023';
    END IF;

    IF p_min_price IS NOT NULL
       AND p_max_price IS NOT NULL
       AND p_min_price > p_max_price THEN

        RAISE EXCEPTION 'Invalid price range.'
            USING ERRCODE = '22023';
    END IF;

    IF p_sort_by NOT IN (
        'product_id', 'name', 'category', 'price', 'stock'
    ) THEN
        RAISE EXCEPTION 'Unsupported sorting field.'
            USING ERRCODE = '22023';
    END IF;

    IF UPPER(p_sort_order) NOT IN ('ASC', 'DESC') THEN
        RAISE EXCEPTION 'Invalid sort direction.'
            USING ERRCODE = '22023';
    END IF;

    v_offset := (p_page::BIGINT - 1) * p_limit;

    SELECT COUNT(*)
    INTO v_total
    FROM products
    WHERE state = 'ACTIVE'
      AND (
          p_category IS NULL
          OR LOWER(category) = LOWER(p_category)
      )
      AND (
          p_min_price IS NULL
          OR price >= p_min_price
      )
      AND (
          p_max_price IS NULL
          OR price <= p_max_price
      );

    v_pages := CEIL(v_total::NUMERIC / p_limit);

    SELECT COALESCE(
        JSONB_AGG(
            TO_JSONB(selected)
            ORDER BY
                CASE WHEN p_sort_by = 'product_id'
                    AND UPPER(p_sort_order) = 'ASC'
                    THEN product_id END ASC,

                CASE WHEN p_sort_by = 'product_id'
                    AND UPPER(p_sort_order) = 'DESC'
                    THEN product_id END DESC,

                CASE WHEN p_sort_by = 'name'
                    AND UPPER(p_sort_order) = 'ASC'
                    THEN name END ASC,

                CASE WHEN p_sort_by = 'name'
                    AND UPPER(p_sort_order) = 'DESC'
                    THEN name END DESC,

                CASE WHEN p_sort_by = 'category'
                    AND UPPER(p_sort_order) = 'ASC'
                    THEN category END ASC,

                CASE WHEN p_sort_by = 'category'
                    AND UPPER(p_sort_order) = 'DESC'
                    THEN category END DESC,

                CASE WHEN p_sort_by = 'price'
                    AND UPPER(p_sort_order) = 'ASC'
                    THEN price END ASC,

                CASE WHEN p_sort_by = 'price'
                    AND UPPER(p_sort_order) = 'DESC'
                    THEN price END DESC,

                CASE WHEN p_sort_by = 'stock'
                    AND UPPER(p_sort_order) = 'ASC'
                    THEN stock END ASC,

                CASE WHEN p_sort_by = 'stock'
                    AND UPPER(p_sort_order) = 'DESC'
                    THEN stock END DESC,

                product_id ASC
        ),
        '[]'::JSONB
    )
    INTO v_data
    FROM (
        SELECT *
        FROM products
        WHERE state = 'ACTIVE'
          AND (
              p_category IS NULL
              OR LOWER(category) = LOWER(p_category)
          )
          AND (
              p_min_price IS NULL
              OR price >= p_min_price
          )
          AND (
              p_max_price IS NULL
              OR price <= p_max_price
          )
        ORDER BY
            CASE WHEN p_sort_by = 'product_id'
                AND UPPER(p_sort_order) = 'ASC'
                THEN product_id END ASC,

            CASE WHEN p_sort_by = 'product_id'
                AND UPPER(p_sort_order) = 'DESC'
                THEN product_id END DESC,

            CASE WHEN p_sort_by = 'name'
                AND UPPER(p_sort_order) = 'ASC'
                THEN name END ASC,

            CASE WHEN p_sort_by = 'name'
                AND UPPER(p_sort_order) = 'DESC'
                THEN name END DESC,

            CASE WHEN p_sort_by = 'category'
                AND UPPER(p_sort_order) = 'ASC'
                THEN category END ASC,

            CASE WHEN p_sort_by = 'category'
                AND UPPER(p_sort_order) = 'DESC'
                THEN category END DESC,

            CASE WHEN p_sort_by = 'price'
                AND UPPER(p_sort_order) = 'ASC'
                THEN price END ASC,

            CASE WHEN p_sort_by = 'price'
                AND UPPER(p_sort_order) = 'DESC'
                THEN price END DESC,

            CASE WHEN p_sort_by = 'stock'
                AND UPPER(p_sort_order) = 'ASC'
                THEN stock END ASC,

            CASE WHEN p_sort_by = 'stock'
                AND UPPER(p_sort_order) = 'DESC'
                THEN stock END DESC,

            product_id ASC

        LIMIT p_limit
        OFFSET v_offset
    ) AS selected;

    RETURN JSONB_BUILD_OBJECT(
        'data', v_data,
        'pagination', JSONB_BUILD_OBJECT(
            'page', p_page,
            'limit', p_limit,
            'total', v_total,
            'total_pages', v_pages,
            'has_next', v_offset + p_limit < v_total,
            'has_previous', p_page > 1
        )
    );
END;
$$;

-- ============================================================
-- 16. RESOURCE VIEW
-- ============================================================

CREATE OR REPLACE VIEW active_products AS
SELECT
    product_id,
    name,
    category,
    price,
    stock,
    version,
    created_at,
    updated_at
FROM products
WHERE state = 'ACTIVE';

-- ============================================================
-- 17. REPORTING VIEW
-- ============================================================

CREATE OR REPLACE VIEW category_inventory_report AS
SELECT
    category,
    COUNT(*) AS product_count,
    SUM(stock) AS total_stock,
    ROUND(AVG(price), 2) AS average_price,
    ROUND(SUM(price * stock), 2) AS inventory_value
FROM products
WHERE state = 'ACTIVE'
GROUP BY category;

-- ============================================================
-- 18. API RESPONSE PERFORMANCE REPORT
-- ============================================================

CREATE OR REPLACE VIEW api_performance_report AS
SELECT
    operation,
    COUNT(*) AS request_count,
    ROUND(AVG(response_time_ms), 2) AS average_response_ms,
    MAX(response_time_ms) AS maximum_response_ms,
    COUNT(*) FILTER (
        WHERE http_status >= 400
    ) AS failed_requests,
    ROUND(
        100.0 * COUNT(*) FILTER (
            WHERE http_status >= 400
        ) / NULLIF(COUNT(*), 0),
        2
    ) AS failure_percentage
FROM api_request_logs
GROUP BY operation;

-- ============================================================
-- 19. SAMPLE USERS
-- ============================================================

INSERT INTO api_users (username, role)
VALUES
('api_admin', 'ADMIN'),
('product_editor', 'EDITOR'),
('report_viewer', 'VIEWER');

-- ============================================================
-- 20. SAMPLE RESOURCE DATA
-- ============================================================

INSERT INTO products (
    name,
    category,
    price,
    stock
)
VALUES
('Laptop Pro', 'Electronics', 85000, 12),
('Monitor 27', 'Electronics', 22000, 15),
('Mechanical Keyboard', 'Electronics', 4500, 30),
('Office Chair', 'Furniture', 12000, 8),
('Office Desk', 'Furniture', 9500, 6),
('Wireless Mouse', 'Electronics', 900, 40),
('Laptop Stand', 'Accessories', 1800, 25),
('USB Hub', 'Accessories', 1200, 18);

-- ============================================================
-- 21. SAMPLE RESOURCE STATES
-- ============================================================

UPDATE products
SET state = 'ARCHIVED'
WHERE name = 'Laptop Stand';

UPDATE products
SET state = 'DELETED'
WHERE name = 'USB Hub';

-- ============================================================
-- 22. SAMPLE API REQUEST RECORDS
-- ============================================================

INSERT INTO api_request_logs (
    user_id,
    operation,
    resource_path,
    http_status,
    outcome,
    response_time_ms
)
SELECT
    user_id,
    'GET',
    '/api/v1/products',
    200,
    'SUCCESS',
    24
FROM api_users
WHERE username = 'report_viewer';

INSERT INTO api_request_logs (
    user_id,
    operation,
    resource_path,
    http_status,
    outcome,
    response_time_ms
)
SELECT
    user_id,
    'POST',
    '/api/v1/products',
    201,
    'SUCCESS',
    45
FROM api_users
WHERE username = 'product_editor';

INSERT INTO api_request_logs (
    user_id,
    operation,
    resource_path,
    http_status,
    outcome,
    response_time_ms
)
SELECT
    user_id,
    'PATCH',
    '/api/v1/products/999',
    404,
    'CLIENT_ERROR',
    12
FROM api_users
WHERE username = 'product_editor';

-- ============================================================
-- 23. CRUD TRANSACTION EXAMPLE
-- ============================================================

BEGIN;

SELECT create_product(
    'Network Adapter',
    'Electronics',
    2500,
    20
) AS created_product_id;

COMMIT;

-- ============================================================
-- 24. UPDATE TRANSACTION
-- ============================================================

BEGIN;

SELECT replace_product(
    1,
    'Laptop Pro Updated',
    'Electronics',
    89000,
    10,
    (SELECT version FROM products WHERE product_id = 1)
) AS new_version;

COMMIT;

-- ============================================================
-- 25. PARTIAL UPDATE EXAMPLE
-- ============================================================

BEGIN;

SELECT patch_product(
    2,
    '{"price": 21500, "stock": 18}'::JSONB,
    (SELECT version FROM products WHERE product_id = 2)
) AS new_version;

COMMIT;

-- ============================================================
-- 26. PAGINATION QUERY
-- ============================================================

SELECT search_products(
    p_page => 1,
    p_limit => 3
);

-- ============================================================
-- 27. FILTERING QUERY
-- ============================================================

SELECT search_products(
    p_page => 1,
    p_limit => 10,
    p_category => 'Electronics',
    p_min_price => 1000,
    p_max_price => 90000
);

-- ============================================================
-- 28. SORTING QUERY
-- ============================================================

SELECT search_products(
    p_page => 1,
    p_limit => 5,
    p_sort_by => 'price',
    p_sort_order => 'DESC'
);

-- ============================================================
-- 29. COMBINED FILTERING AND PAGINATION
-- ============================================================

SELECT search_products(
    p_page => 1,
    p_limit => 2,
    p_category => 'Electronics',
    p_min_price => 1000,
    p_max_price => 90000,
    p_sort_by => 'price',
    p_sort_order => 'ASC'
);

-- ============================================================
-- 30. CTE: PRODUCT INVENTORY ANALYSIS
-- ============================================================

WITH inventory AS (
    SELECT
        category,
        COUNT(*) AS item_count,
        SUM(stock) AS total_stock,
        SUM(price * stock) AS inventory_value
    FROM active_products
    GROUP BY category
),
ranked_inventory AS (
    SELECT
        *,
        DENSE_RANK() OVER (
            ORDER BY inventory_value DESC
        ) AS category_rank
    FROM inventory
)
SELECT *
FROM ranked_inventory
ORDER BY category_rank;

-- ============================================================
-- 31. REVIEW API PERMISSIONS
-- ============================================================

SELECT
    username,
    role,
    can_perform_operation(
        user_id,
        'GET'
    ) AS can_read,
    can_perform_operation(
        user_id,
        'POST'
    ) AS can_create,
    can_perform_operation(
        user_id,
        'DELETE'
    ) AS can_delete
FROM api_users
ORDER BY user_id;

-- ============================================================
-- 32. REQUEST ERROR REPORT
-- ============================================================

SELECT
    http_status,
    COUNT(*) AS request_count,
    COUNT(*) FILTER (
        WHERE outcome = 'CLIENT_ERROR'
    ) AS client_errors,
    COUNT(*) FILTER (
        WHERE outcome = 'SERVER_ERROR'
    ) AS server_errors
FROM api_request_logs
GROUP BY http_status
ORDER BY http_status;

-- ============================================================
-- 33. RESOURCE CHANGE HISTORY
-- ============================================================

SELECT
    audit_id,
    product_id,
    operation,
    previous_data,
    new_data,
    changed_at
FROM product_audit
ORDER BY changed_at DESC;

-- ============================================================
-- 34. HTTP STATUS REFERENCE
-- ============================================================

SELECT
    status_code,
    status_name,
    description
FROM http_status_reference
ORDER BY status_code;

-- ============================================================
-- 35. INVENTORY REPORT
-- ============================================================

SELECT *
FROM category_inventory_report
ORDER BY inventory_value DESC;

-- ============================================================
-- 36. API PERFORMANCE REPORT
-- ============================================================

SELECT *
FROM api_performance_report
ORDER BY request_count DESC;

-- ============================================================
-- 37. ELIGIBILITY AND RESOURCE VALIDATION
-- ============================================================

SELECT
    product_id,
    name,
    price,
    stock,
    version,
    CASE
        WHEN state <> 'ACTIVE' THEN 'NOT_AVAILABLE'
        WHEN price < 0 THEN 'INVALID_PRICE'
        WHEN stock < 0 THEN 'INVALID_STOCK'
        ELSE 'VALID'
    END AS resource_validation
FROM products
ORDER BY product_id;

-- ============================================================
-- 38. SOFT DELETE EXAMPLE
-- ============================================================

BEGIN;

SELECT delete_product(
    3,
    (SELECT version FROM products WHERE product_id = 3)
);

COMMIT;

-- ============================================================
-- 39. RESOURCE RETRIEVAL AFTER DELETION
-- ============================================================

SELECT *
FROM active_products
WHERE product_id = 3;

-- ============================================================
-- 40. CONCURRENCY DEMONSTRATION
-- ============================================================

-- A client should supply the resource version it previously read.
-- If another transaction updates the resource first, the version
-- comparison prevents the stale update.

-- Example:
-- SELECT replace_product(
--     1,
--     'Laptop Pro',
--     'Electronics',
--     90000,
--     9,
--     1
-- );
--
-- If the current version is no longer 1, PostgreSQL raises a
-- serialization-style conflict instead of accepting stale data.

-- ============================================================
-- 41. QUERY PLAN INSPECTION
-- ============================================================

EXPLAIN
SELECT *
FROM active_products
WHERE category = 'Electronics'
  AND price BETWEEN 1000 AND 90000
ORDER BY price, product_id
LIMIT 10;

-- ============================================================
-- 42. DATA INTEGRITY CHECKS
-- ============================================================

SELECT
    COUNT(*) FILTER (
        WHERE name IS NULL OR LENGTH(TRIM(name)) = 0
    ) AS invalid_names,

    COUNT(*) FILTER (
        WHERE price < 0
    ) AS invalid_prices,

    COUNT(*) FILTER (
        WHERE stock < 0
    ) AS invalid_stock,

    COUNT(*) FILTER (
        WHERE version < 1
    ) AS invalid_versions
FROM products;

COMMIT;

-- ============================================================
-- END OF REST API DESIGN DATABASE IMPLEMENTATION
-- ============================================================
