/*
===============================================================================
DATABASE DESIGN: NORMALIZATION, RELATIONSHIPS, CONSTRAINTS, INDEXES, TRANSACTIONS
===============================================================================

Database: PostgreSQL 14+
Schema: retail

Business scenario:
A customer purchases products belonging to product categories.
Orders contain multiple products. Each order item stores the agreed
purchase price, preserving historical financial information.

Demonstrates:
1. First, Second and Third Normal Forms
2. Primary and foreign keys
3. One-to-many relationships
4. Many-to-many relationships
5. Unique and check constraints
6. Referential actions
7. Indexes and query planning
8. Transactions and rollback
9. Views and reporting
10. Functions and procedures
11. Triggers
12. Concurrency and row locking
13. Data integrity validation

Execution:
Run the complete script using psql or a PostgreSQL-compatible client.
===============================================================================
*/

BEGIN;

CREATE SCHEMA IF NOT EXISTS retail;

SET search_path TO retail, public;

-- ============================================================================
-- 1. NORMALIZED RELATIONAL TABLES
-- ============================================================================

CREATE TABLE IF NOT EXISTS customers (
    customer_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    customer_name VARCHAR(100) NOT NULL,
    email VARCHAR(254) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_customer_name
        CHECK (length(trim(customer_name)) BETWEEN 2 AND 100),

    CONSTRAINT chk_customer_email
        CHECK (
            email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        ),

    CONSTRAINT uq_customer_email
        UNIQUE (email)
);

CREATE TABLE IF NOT EXISTS categories (
    category_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_name VARCHAR(100) NOT NULL,

    CONSTRAINT uq_category_name
        UNIQUE (category_name),

    CONSTRAINT chk_category_name
        CHECK (length(trim(category_name)) > 0)
);

CREATE TABLE IF NOT EXISTS products (
    product_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    category_id BIGINT NOT NULL,

    product_name VARCHAR(150) NOT NULL,

    unit_price NUMERIC(12, 2) NOT NULL,

    stock_quantity INTEGER NOT NULL DEFAULT 0,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_product_category
        FOREIGN KEY (category_id)
        REFERENCES categories(category_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT chk_product_price
        CHECK (unit_price >= 0),

    CONSTRAINT chk_product_stock
        CHECK (stock_quantity >= 0),

    CONSTRAINT chk_product_name
        CHECK (length(trim(product_name)) > 0),

    CONSTRAINT uq_category_product_name
        UNIQUE (category_id, product_name)
);

CREATE TABLE IF NOT EXISTS orders (
    order_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    customer_id BIGINT NOT NULL,

    order_date TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',

    version BIGINT NOT NULL DEFAULT 0,

    CONSTRAINT fk_order_customer
        FOREIGN KEY (customer_id)
        REFERENCES customers(customer_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT chk_order_status
        CHECK (
            status IN (
                'PENDING',
                'CONFIRMED',
                'SHIPPED',
                'CANCELLED'
            )
        ),

    CONSTRAINT chk_order_version
        CHECK (version >= 0)
);

-- This junction table resolves the many-to-many relationship
-- between orders and products.

CREATE TABLE IF NOT EXISTS order_items (
    order_id BIGINT NOT NULL,

    product_id BIGINT NOT NULL,

    quantity INTEGER NOT NULL,

    unit_price NUMERIC(12, 2) NOT NULL,

    PRIMARY KEY (order_id, product_id),

    CONSTRAINT fk_item_order
        FOREIGN KEY (order_id)
        REFERENCES orders(order_id)
        ON UPDATE CASCADE
        ON DELETE CASCADE,

    CONSTRAINT fk_item_product
        FOREIGN KEY (product_id)
        REFERENCES products(product_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT chk_item_quantity
        CHECK (quantity > 0),

    CONSTRAINT chk_item_price
        CHECK (unit_price >= 0)
);

-- Audit table captures order state transitions.

CREATE TABLE IF NOT EXISTS order_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    order_id BIGINT NOT NULL,

    old_status VARCHAR(20),

    new_status VARCHAR(20) NOT NULL,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    database_user NAME NOT NULL DEFAULT CURRENT_USER,

    CONSTRAINT fk_audit_order
        FOREIGN KEY (order_id)
        REFERENCES orders(order_id)
        ON DELETE RESTRICT
);

-- ============================================================================
-- 2. INDEXES
-- ============================================================================

-- Unique constraints already create supporting unique indexes.

CREATE INDEX IF NOT EXISTS idx_products_category
    ON products(category_id);

CREATE INDEX IF NOT EXISTS idx_products_price
    ON products(unit_price);

CREATE INDEX IF NOT EXISTS idx_orders_customer_date
    ON orders(customer_id, order_date DESC);

CREATE INDEX IF NOT EXISTS idx_orders_status_date
    ON orders(status, order_date DESC);

CREATE INDEX IF NOT EXISTS idx_order_items_product
    ON order_items(product_id);

CREATE INDEX IF NOT EXISTS idx_audit_order_date
    ON order_audit(order_id, changed_at DESC);

-- ============================================================================
-- 3. ORDER STATUS VALIDATION
-- ============================================================================

CREATE OR REPLACE FUNCTION validate_order_transition()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status = OLD.status THEN
        RETURN NEW;
    END IF;

    IF NOT (
        (OLD.status = 'PENDING'
            AND NEW.status IN ('CONFIRMED', 'CANCELLED'))
        OR
        (OLD.status = 'CONFIRMED'
            AND NEW.status IN ('SHIPPED', 'CANCELLED'))
    ) THEN
        RAISE EXCEPTION
            'Invalid order transition: % -> %',
            OLD.status,
            NEW.status;
    END IF;

    NEW.version := OLD.version + 1;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_order_transition ON orders;

CREATE TRIGGER trg_validate_order_transition
BEFORE UPDATE OF status
ON orders
FOR EACH ROW
EXECUTE FUNCTION validate_order_transition();

-- ============================================================================
-- 4. AUDIT TRIGGER
-- ============================================================================

CREATE OR REPLACE FUNCTION audit_order_status()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.status IS DISTINCT FROM OLD.status THEN

        INSERT INTO order_audit (
            order_id,
            old_status,
            new_status
        )
        VALUES (
            NEW.order_id,
            OLD.status,
            NEW.status
        );

    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_order_status ON orders;

CREATE TRIGGER trg_audit_order_status
AFTER UPDATE OF status
ON orders
FOR EACH ROW
EXECUTE FUNCTION audit_order_status();

-- ============================================================================
-- 5. ORDER CREATION FUNCTION
-- ============================================================================

CREATE OR REPLACE FUNCTION create_order(
    p_customer_id BIGINT,
    p_product_ids BIGINT[],
    p_quantities INTEGER[]
)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_order_id BIGINT;
    v_count INTEGER;
    v_index INTEGER;
    v_product_id BIGINT;
    v_quantity INTEGER;
    v_price NUMERIC(12, 2);
    v_stock INTEGER;
BEGIN
    IF p_product_ids IS NULL OR p_quantities IS NULL THEN
        RAISE EXCEPTION 'Product and quantity arrays are required';
    END IF;

    IF cardinality(p_product_ids) = 0
       OR cardinality(p_product_ids) <> cardinality(p_quantities) THEN
        RAISE EXCEPTION 'Product and quantity arrays must have equal nonzero length';
    END IF;

    IF array_ndims(p_product_ids) <> 1
       OR array_ndims(p_quantities) <> 1 THEN
        RAISE EXCEPTION 'Only one-dimensional arrays are supported';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_product_ids) AS x(product_id)
        GROUP BY product_id
        HAVING COUNT(*) > 1
    ) THEN
        RAISE EXCEPTION 'Duplicate products are not allowed';
    END IF;

    SELECT COUNT(*)
    INTO v_count
    FROM customers
    WHERE customer_id = p_customer_id;

    IF v_count = 0 THEN
        RAISE EXCEPTION 'Customer % does not exist', p_customer_id;
    END IF;

    -- Locks on products serialize concurrent stock deductions.
    -- Ordering locks by product ID reduces deadlock risk.

    FOR v_product_id IN
        SELECT product_id
        FROM unnest(p_product_ids) AS x(product_id)
        ORDER BY product_id
    LOOP
        SELECT unit_price, stock_quantity
        INTO v_price, v_stock
        FROM products
        WHERE product_id = v_product_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Product % does not exist', v_product_id;
        END IF;

        v_index := array_position(p_product_ids, v_product_id);
        v_quantity := p_quantities[v_index];

        IF v_quantity IS NULL OR v_quantity <= 0 THEN
            RAISE EXCEPTION 'Invalid quantity for product %', v_product_id;
        END IF;

        IF v_stock < v_quantity THEN
            RAISE EXCEPTION
                'Insufficient stock for product %. Available: %, requested: %',
                v_product_id,
                v_stock,
                v_quantity;
        END IF;
    END LOOP;

    INSERT INTO orders(customer_id)
    VALUES (p_customer_id)
    RETURNING order_id INTO v_order_id;

    FOR v_index IN 1..cardinality(p_product_ids)
    LOOP
        v_product_id := p_product_ids[v_index];
        v_quantity := p_quantities[v_index];

        SELECT unit_price
        INTO v_price
        FROM products
        WHERE product_id = v_product_id;

        INSERT INTO order_items (
            order_id,
            product_id,
            quantity,
            unit_price
        )
        VALUES (
            v_order_id,
            v_product_id,
            v_quantity,
            v_price
        );

        UPDATE products
        SET stock_quantity = stock_quantity - v_quantity
        WHERE product_id = v_product_id;
    END LOOP;

    RETURN v_order_id;
END;
$$;

-- ============================================================================
-- 6. ORDER CANCELLATION PROCEDURE
-- ============================================================================

CREATE OR REPLACE PROCEDURE cancel_order(
    p_order_id BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_status VARCHAR(20);
    v_item RECORD;
BEGIN
    SELECT status
    INTO v_status
    FROM orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % does not exist', p_order_id;
    END IF;

    IF v_status = 'CANCELLED' THEN
        RAISE EXCEPTION 'Order is already cancelled';
    END IF;

    IF v_status NOT IN ('PENDING', 'CONFIRMED') THEN
        RAISE EXCEPTION 'This order cannot be cancelled';
    END IF;

    -- Lock product rows in ascending order before returning stock.
    FOR v_item IN
        SELECT product_id, quantity
        FROM order_items
        WHERE order_id = p_order_id
        ORDER BY product_id
    LOOP
        UPDATE products
        SET stock_quantity = stock_quantity + v_item.quantity
        WHERE product_id = v_item.product_id;
    END LOOP;

    UPDATE orders
    SET status = 'CANCELLED'
    WHERE order_id = p_order_id;
END;
$$;

-- ============================================================================
-- 7. NORMALIZED REPORTING VIEW
-- ============================================================================

CREATE OR REPLACE VIEW order_summary AS
SELECT
    o.order_id,
    o.customer_id,
    c.customer_name,
    o.order_date,
    o.status,

    COUNT(oi.product_id) AS product_lines,

    COALESCE(
        SUM(oi.quantity),
        0
    ) AS total_units,

    COALESCE(
        SUM(oi.quantity * oi.unit_price),
        0
    )::NUMERIC(14, 2) AS total_amount

FROM orders o

JOIN customers c
    ON c.customer_id = o.customer_id

LEFT JOIN order_items oi
    ON oi.order_id = o.order_id

GROUP BY
    o.order_id,
    o.customer_id,
    c.customer_name,
    o.order_date,
    o.status;

-- ============================================================================
-- 8. SAMPLE DATA
-- ============================================================================

INSERT INTO customers(customer_name, email)
VALUES
    ('Atul Pandey', 'atul@example.com'),
    ('Rahul Sharma', 'rahul@example.com'),
    ('Priya Singh', 'priya@example.com')
ON CONFLICT (email) DO NOTHING;

INSERT INTO categories(category_name)
VALUES
    ('Electronics'),
    ('Accessories'),
    ('Computing')
ON CONFLICT (category_name) DO NOTHING;

INSERT INTO products(
    category_id,
    product_name,
    unit_price,
    stock_quantity
)
SELECT
    c.category_id,
    x.product_name,
    x.unit_price,
    x.stock_quantity
FROM (
    VALUES
        ('Electronics', 'Smartphone', 35000.00::NUMERIC, 20),
        ('Electronics', 'Tablet', 28000.00::NUMERIC, 15),
        ('Accessories', 'Wireless Mouse', 1200.00::NUMERIC, 50),
        ('Accessories', 'Keyboard', 2500.00::NUMERIC, 30),
        ('Computing', 'Business Laptop', 65000.00::NUMERIC, 10)
) AS x(category_name, product_name, unit_price, stock_quantity)
JOIN categories c
    ON c.category_name = x.category_name
ON CONFLICT (category_id, product_name) DO NOTHING;

COMMIT;

-- ============================================================================
-- 9. TRANSACTION DEMONSTRATION
-- ============================================================================

-- A successful order commits all related changes together.

BEGIN;

SELECT create_order(
    (SELECT customer_id
     FROM customers
     WHERE email = 'atul@example.com'),

    ARRAY[
        (SELECT product_id
         FROM products
         WHERE product_name = 'Business Laptop'
         LIMIT 1),

        (SELECT product_id
         FROM products
         WHERE product_name = 'Wireless Mouse'
         LIMIT 1)
    ]::BIGINT[],

    ARRAY[1, 2]::INTEGER[]
) AS created_order_id;

COMMIT;

-- ============================================================================
-- 10. RETRIEVAL QUERIES
-- ============================================================================

-- Customer order history.

SELECT
    order_id,
    order_date,
    status,
    total_amount
FROM order_summary
WHERE customer_id = (
    SELECT customer_id
    FROM customers
    WHERE email = 'atul@example.com'
)
ORDER BY order_date DESC;

-- Products with category names.

SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.unit_price,
    p.stock_quantity
FROM products p
JOIN categories c
    ON c.category_id = p.category_id
ORDER BY c.category_name, p.product_name;

-- ============================================================================
-- 11. AGGREGATION AND REPORTING
-- ============================================================================

-- Revenue by order status.

SELECT
    status,
    COUNT(*) AS order_count,
    SUM(total_amount) AS order_value
FROM order_summary
GROUP BY status
ORDER BY status;

-- Customer lifetime order value.

SELECT
    c.customer_id,
    c.customer_name,
    COUNT(DISTINCT o.order_id) AS order_count,
    COALESCE(
        SUM(oi.quantity * oi.unit_price),
        0
    ) AS lifetime_value
FROM customers c
LEFT JOIN orders o
    ON o.customer_id = c.customer_id
LEFT JOIN order_items oi
    ON oi.order_id = o.order_id
GROUP BY c.customer_id, c.customer_name
ORDER BY lifetime_value DESC;

-- Product demand.

SELECT
    p.product_id,
    p.product_name,
    COALESCE(SUM(oi.quantity), 0) AS units_sold
FROM products p
LEFT JOIN order_items oi
    ON oi.product_id = p.product_id
GROUP BY p.product_id, p.product_name
ORDER BY units_sold DESC;

-- ============================================================================
-- 12. CTE AND WORKFLOW PROCESSING
-- ============================================================================

WITH order_totals AS (
    SELECT
        order_id,
        customer_id,
        total_amount,
        status
    FROM order_summary
),
customer_rankings AS (
    SELECT
        customer_id,
        SUM(total_amount) AS lifetime_value,
        COUNT(*) AS order_count
    FROM order_totals
    GROUP BY customer_id
)
SELECT
    c.customer_name,
    r.order_count,
    r.lifetime_value,
    DENSE_RANK() OVER (
        ORDER BY r.lifetime_value DESC
    ) AS customer_rank
FROM customer_rankings r
JOIN customers c
    ON c.customer_id = r.customer_id
ORDER BY customer_rank;

-- ============================================================================
-- 13. ELIGIBILITY AND DATA VALIDATION
-- ============================================================================

-- Identify customers eligible for another order based on active history.

SELECT
    c.customer_id,
    c.customer_name,
    COUNT(o.order_id) AS active_orders,
    CASE
        WHEN COUNT(o.order_id) = 0 THEN 'ELIGIBLE'
        ELSE 'HAS_ACTIVE_ORDERS'
    END AS order_activity
FROM customers c
LEFT JOIN orders o
    ON o.customer_id = c.customer_id
   AND o.status IN ('PENDING', 'CONFIRMED')
GROUP BY c.customer_id, c.customer_name;

-- Detect products with low stock.

SELECT
    product_id,
    product_name,
    stock_quantity
FROM products
WHERE stock_quantity <= 5
ORDER BY stock_quantity;

-- Referential integrity inspection.

SELECT
    conname,
    conrelid::REGCLASS AS table_name,
    contype
FROM pg_constraint
WHERE connamespace = 'retail'::REGNAMESPACE
ORDER BY conrelid::REGCLASS::TEXT, conname;

-- ============================================================================
-- 14. INDEX QUERY PLAN
-- ============================================================================

EXPLAIN (ANALYZE, BUFFERS)
SELECT
    order_id,
    order_date,
    status
FROM orders
WHERE customer_id = 1
ORDER BY order_date DESC;

-- ============================================================================
-- 15. AUDIT REPORT
-- ============================================================================

SELECT
    a.audit_id,
    a.order_id,
    a.old_status,
    a.new_status,
    a.changed_at,
    a.database_user
FROM order_audit a
ORDER BY a.changed_at DESC;

-- ============================================================================
-- 16. EXPLICIT TRANSACTION ROLLBACK TEST
-- ============================================================================

BEGIN;

UPDATE products
SET stock_quantity = stock_quantity + 100
WHERE product_name = 'Business Laptop';

-- Demonstrate rollback. The temporary inventory change is discarded.
ROLLBACK;

-- Verify that inventory remains unchanged by the test transaction.
SELECT
    product_id,
    product_name,
    stock_quantity
FROM products
WHERE product_name = 'Business Laptop';

-- ============================================================================
-- 17. ORDER CANCELLATION TEST
-- ============================================================================

-- Execute against the latest eligible order if one exists.
-- The procedure restores inventory and updates the audit history.

DO $$
DECLARE
    v_order_id BIGINT;
BEGIN
    SELECT order_id
    INTO v_order_id
    FROM orders
    WHERE status = 'PENDING'
    ORDER BY order_id DESC
    LIMIT 1;

    IF v_order_id IS NOT NULL THEN
        CALL cancel_order(v_order_id);
    END IF;
END;
$$;

-- ============================================================================
-- 18. FINAL DATABASE VALIDATION
-- ============================================================================

-- Check for broken product-category relationships.

SELECT p.product_id
FROM products p
LEFT JOIN categories c
    ON c.category_id = p.category_id
WHERE c.category_id IS NULL;

-- Check for broken order-customer relationships.

SELECT o.order_id
FROM orders o
LEFT JOIN customers c
    ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL;

-- Check for orphaned order items.

SELECT oi.order_id, oi.product_id
FROM order_items oi
LEFT JOIN orders o
    ON o.order_id = oi.order_id
LEFT JOIN products p
    ON p.product_id = oi.product_id
WHERE o.order_id IS NULL
   OR p.product_id IS NULL;

-- Final database summary.

SELECT
    (SELECT COUNT(*) FROM customers) AS customers,
    (SELECT COUNT(*) FROM categories) AS categories,
    (SELECT COUNT(*) FROM products) AS products,
    (SELECT COUNT(*) FROM orders) AS orders,
    (SELECT COUNT(*) FROM order_items) AS order_items,
    (SELECT COUNT(*) FROM order_audit) AS audit_events;
