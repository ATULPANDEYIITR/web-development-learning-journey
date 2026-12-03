/*
===============================================================================
SQL FUNDAMENTALS: POSTGRESQL
===============================================================================

Core operations:
    SELECT
    INSERT
    UPDATE
    DELETE
    WHERE
    ORDER BY
    GROUP BY

Execution:
    psql -U postgres -d postgres -f sql_fundamentals.sql

The script creates a dedicated schema and uses sample inventory records.
It is safe to execute repeatedly because the demonstration schema is reset.
*/

BEGIN;

DROP SCHEMA IF EXISTS sql_fundamentals CASCADE;

CREATE SCHEMA sql_fundamentals;

SET search_path TO sql_fundamentals, public;

-- ============================================================================
-- 1. TABLE DESIGN
-- ============================================================================

CREATE TABLE categories (
    category_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name VARCHAR(100) NOT NULL UNIQUE,
    description TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT category_name_not_empty
        CHECK (LENGTH(TRIM(category_name)) > 0)
);

CREATE TABLE products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    product_name VARCHAR(150) NOT NULL,

    category_id BIGINT NOT NULL,

    price NUMERIC(12, 2) NOT NULL,

    stock INTEGER NOT NULL DEFAULT 0,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    updated_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT product_name_not_empty
        CHECK (LENGTH(TRIM(product_name)) > 0),

    CONSTRAINT product_price_nonnegative
        CHECK (price >= 0),

    CONSTRAINT product_stock_nonnegative
        CHECK (stock >= 0),

    CONSTRAINT product_category_fk
        FOREIGN KEY (category_id)
        REFERENCES categories(category_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
);

-- ============================================================================
-- 2. INDEXES
-- ============================================================================

CREATE INDEX idx_products_category
    ON products(category_id);

CREATE INDEX idx_products_price
    ON products(price);

CREATE INDEX idx_products_stock
    ON products(stock);

CREATE INDEX idx_products_active_price
    ON products(price)
    WHERE is_active = TRUE;

CREATE INDEX idx_products_category_price
    ON products(category_id, price);

-- ============================================================================
-- 3. AUTOMATIC UPDATE TIMESTAMP
-- ============================================================================

CREATE OR REPLACE FUNCTION update_modified_timestamp()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_products_updated_at
BEFORE UPDATE ON products
FOR EACH ROW
EXECUTE FUNCTION update_modified_timestamp();

-- ============================================================================
-- 4. INSERT: CATEGORY RECORDS
-- ============================================================================

INSERT INTO categories (category_name, description)
VALUES
    ('Electronics', 'Electronic devices and accessories'),
    ('Furniture', 'Office and household furniture'),
    ('Stationery', 'Office writing and paper products');

-- INSERT: PRODUCT RECORDS

INSERT INTO products (
    product_name,
    category_id,
    price,
    stock
)
SELECT
    sample.product_name,
    category.category_id,
    sample.price,
    sample.stock
FROM (
    VALUES
        ('Laptop', 'Electronics', 65000.00, 12),
        ('Smartphone', 'Electronics', 35000.00, 25),
        ('Monitor', 'Electronics', 18000.00, 8),
        ('Office Chair', 'Furniture', 8500.00, 15),
        ('Office Desk', 'Furniture', 12000.00, 7),
        ('Notebook', 'Stationery', 120.00, 100),
        ('Pen', 'Stationery', 25.00, 0)
) AS sample(product_name, category_name, price, stock)
JOIN categories AS category
    ON category.category_name = sample.category_name;

COMMIT;

-- ============================================================================
-- 5. SELECT: RETRIEVE ALL RECORDS
-- ============================================================================

SELECT *
FROM products
ORDER BY product_id;

-- SELECT specific columns

SELECT
    product_id,
    product_name,
    price,
    stock
FROM products;

-- SELECT with JOIN

SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.price,
    p.stock
FROM products AS p
INNER JOIN categories AS c
    ON c.category_id = p.category_id
ORDER BY p.product_id;

-- ============================================================================
-- 6. WHERE: FILTER RECORDS
-- ============================================================================

-- Equality

SELECT *
FROM products
WHERE price = 35000;

-- Comparison

SELECT *
FROM products
WHERE price > 10000;

-- Multiple conditions

SELECT *
FROM products
WHERE price >= 10000
  AND stock >= 5;

-- OR condition

SELECT *
FROM products
WHERE category_id = 1
   OR category_id = 2;

-- BETWEEN

SELECT *
FROM products
WHERE price BETWEEN 1000 AND 40000;

-- IN

SELECT *
FROM products
WHERE category_id IN (1, 3);

-- LIKE

SELECT *
FROM products
WHERE product_name LIKE 'Office%';

-- Case-insensitive search

SELECT *
FROM products
WHERE product_name ILIKE '%phone%';

-- NULL evaluation

SELECT *
FROM products
WHERE updated_at IS NOT NULL;

-- Boolean condition

SELECT *
FROM products
WHERE is_active = TRUE;

-- ============================================================================
-- 7. ORDER BY: SORT RECORDS
-- ============================================================================

-- Ascending order

SELECT
    product_name,
    price
FROM products
ORDER BY price ASC;

-- Descending order

SELECT
    product_name,
    price
FROM products
ORDER BY price DESC;

-- Multiple sorting conditions

SELECT
    product_name,
    price,
    stock
FROM products
ORDER BY price DESC, product_name ASC;

-- Pagination

SELECT *
FROM products
ORDER BY product_id
LIMIT 3 OFFSET 0;

SELECT *
FROM products
ORDER BY product_id
LIMIT 3 OFFSET 3;

-- ============================================================================
-- 8. GROUP BY: AGGREGATE RECORDS
-- ============================================================================

-- Count products by category

SELECT
    c.category_name,
    COUNT(p.product_id) AS product_count
FROM categories AS c
LEFT JOIN products AS p
    ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY c.category_name;

-- Multiple aggregate functions

SELECT
    c.category_name,
    COUNT(p.product_id) AS product_count,
    COALESCE(SUM(p.stock), 0) AS total_stock,
    COALESCE(ROUND(AVG(p.price), 2), 0) AS average_price,
    COALESCE(MIN(p.price), 0) AS minimum_price,
    COALESCE(MAX(p.price), 0) AS maximum_price,
    COALESCE(SUM(p.price * p.stock), 0) AS inventory_value
FROM categories AS c
LEFT JOIN products AS p
    ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY inventory_value DESC;

-- HAVING: filter aggregated groups

SELECT
    category_id,
    COUNT(*) AS product_count,
    SUM(stock) AS total_stock
FROM products
GROUP BY category_id
HAVING COUNT(*) >= 2;

-- GROUP BY multiple columns

SELECT
    category_id,
    is_active,
    COUNT(*) AS product_count,
    AVG(price) AS average_price
FROM products
GROUP BY category_id, is_active
ORDER BY category_id, is_active;

-- ============================================================================
-- 9. UPDATE: MODIFY EXISTING RECORDS
-- ============================================================================

BEGIN;

-- Update one product

UPDATE products
SET stock = 20
WHERE product_id = 1;

-- Update multiple matching records

UPDATE products
SET is_active = FALSE
WHERE stock = 0;

-- Increase selected prices

UPDATE products
SET price = ROUND(price * 1.10, 2)
WHERE category_id = 1
  AND price < 40000;

-- RETURNING displays modified records

UPDATE products
SET stock = stock + 5
WHERE category_id = 2
RETURNING product_id, product_name, stock;

COMMIT;

-- Verify updates

SELECT *
FROM products
ORDER BY product_id;

-- ============================================================================
-- 10. DELETE: REMOVE RECORDS
-- ============================================================================

-- Demonstrate a rollback-safe deletion.

BEGIN;

DELETE FROM products
WHERE product_name = 'Office Desk'
RETURNING product_id, product_name;

ROLLBACK;

-- Delete inactive products with zero stock.

DELETE FROM products
WHERE is_active = FALSE
  AND stock = 0
RETURNING product_id, product_name;

-- Verify deletion results.

SELECT *
FROM products
ORDER BY product_id;

-- ============================================================================
-- 11. VIEWS
-- ============================================================================

CREATE OR REPLACE VIEW product_inventory_report AS
SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.price,
    p.stock,
    p.price * p.stock AS inventory_value,
    p.is_active
FROM products AS p
JOIN categories AS c
    ON c.category_id = p.category_id;

SELECT *
FROM product_inventory_report
ORDER BY inventory_value DESC;

-- ============================================================================
-- 12. FUNCTION: CATEGORY STATISTICS
-- ============================================================================

CREATE OR REPLACE FUNCTION get_category_statistics(
    requested_category BIGINT
)
RETURNS TABLE (
    category_name VARCHAR,
    product_count BIGINT,
    total_stock BIGINT,
    average_price NUMERIC,
    inventory_value NUMERIC
)
LANGUAGE sql
STABLE
AS $$
    SELECT
        c.category_name,
        COUNT(p.product_id),
        COALESCE(SUM(p.stock), 0),
        ROUND(COALESCE(AVG(p.price), 0), 2),
        COALESCE(SUM(p.price * p.stock), 0)
    FROM categories AS c
    LEFT JOIN products AS p
        ON p.category_id = c.category_id
    WHERE c.category_id = requested_category
    GROUP BY c.category_id, c.category_name;
$$;

SELECT *
FROM get_category_statistics(1);

-- ============================================================================
-- 13. PROCEDURE: SAFE STOCK UPDATE
-- ============================================================================

CREATE OR REPLACE PROCEDURE update_product_stock(
    requested_product BIGINT,
    requested_stock INTEGER
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF requested_stock IS NULL OR requested_stock < 0 THEN
        RAISE EXCEPTION 'Stock must be a non-negative integer.';
    END IF;

    UPDATE products
    SET stock = requested_stock
    WHERE product_id = requested_product;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Product % does not exist.', requested_product;
    END IF;
END;
$$;

CALL update_product_stock(1, 35);

SELECT product_id, product_name, stock
FROM products
WHERE product_id = 1;

-- ============================================================================
-- 14. COMMON TABLE EXPRESSIONS
-- ============================================================================

-- Calculate category statistics before selecting high-value groups.

WITH category_summary AS (
    SELECT
        category_id,
        COUNT(*) AS product_count,
        SUM(stock) AS total_stock,
        SUM(price * stock) AS inventory_value
    FROM products
    GROUP BY category_id
)
SELECT
    c.category_name,
    s.product_count,
    s.total_stock,
    s.inventory_value
FROM category_summary AS s
JOIN categories AS c
    ON c.category_id = s.category_id
WHERE s.inventory_value > 10000
ORDER BY s.inventory_value DESC;

-- ============================================================================
-- 15. TRANSACTION AND FAILURE HANDLING
-- ============================================================================

-- This block demonstrates exception handling and rollback.
-- The invalid update is rejected by the CHECK constraint.

DO $$
BEGIN
    BEGIN
        UPDATE products
        SET stock = -10
        WHERE product_id = 1;

        RAISE NOTICE 'Update unexpectedly succeeded.';

    EXCEPTION
        WHEN check_violation THEN
            RAISE NOTICE 'Invalid stock rejected. Changes rolled back.';
    END;
END;
$$;

-- Verify that the original stock remains valid.

SELECT product_id, product_name, stock
FROM products
WHERE product_id = 1;

-- ============================================================================
-- 16. VALIDATION QUERIES
-- ============================================================================

-- Detect products with invalid business values.

SELECT *
FROM products
WHERE price < 0
   OR stock < 0
   OR LENGTH(TRIM(product_name)) = 0;

-- Detect products without a valid category.

SELECT p.*
FROM products AS p
LEFT JOIN categories AS c
    ON c.category_id = p.category_id
WHERE c.category_id IS NULL;

-- Identify products requiring replenishment.

SELECT
    product_id,
    product_name,
    stock
FROM products
WHERE stock < 10
  AND is_active = TRUE
ORDER BY stock ASC;

-- ============================================================================
-- 17. REPORTING
-- ============================================================================

-- Total inventory valuation.

SELECT
    COUNT(*) AS total_products,
    SUM(stock) AS total_units,
    ROUND(SUM(price * stock), 2) AS total_inventory_value
FROM products
WHERE is_active = TRUE;

-- Most expensive product.

SELECT
    product_name,
    price
FROM products
ORDER BY price DESC, product_id ASC
LIMIT 1;

-- Category ranking by inventory value.

SELECT
    category_name,
    SUM(inventory_value) AS total_value,
    RANK() OVER (
        ORDER BY SUM(inventory_value) DESC
    ) AS category_rank
FROM product_inventory_report
GROUP BY category_name
ORDER BY category_rank;

-- ============================================================================
-- 18. QUERY PERFORMANCE
-- ============================================================================

EXPLAIN
SELECT
    product_id,
    product_name,
    price
FROM products
WHERE category_id = 1
  AND price >= 10000
ORDER BY price DESC;

-- Actual execution statistics.

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    product_name,
    price,
    stock
FROM products
WHERE is_active = TRUE
  AND price >= 10000
ORDER BY price DESC;

-- ============================================================================
-- 19. DATA INTEGRITY AND DATABASE SECURITY NOTES
-- ============================================================================

/*
1. Parameterize application queries rather than concatenating user input.
2. Grant only necessary database permissions to application roles.
3. CHECK constraints enforce non-negative prices and stock.
4. Foreign keys prevent invalid category references.
5. Transactions protect multi-statement operations.
6. Indexes improve suitable filtering and sorting workloads.
7. EXPLAIN ANALYZE helps evaluate actual query execution.
8. Avoid SELECT * in performance-sensitive application queries.
9. Use keyset pagination for large, frequently changing datasets.
10. Validate business rules in both application and database layers.
*/

-- ============================================================================
-- 20. FINAL DATABASE STATE
-- ============================================================================

SELECT
    product_id,
    product_name,
    category_id,
    price,
    stock,
    is_active,
    created_at,
    updated_at
FROM products
ORDER BY product_id;

SELECT
    category_name,
    COUNT(p.product_id) AS products,
    COALESCE(SUM(p.stock), 0) AS total_stock
FROM categories AS c
LEFT JOIN products AS p
    ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY c.category_name;
