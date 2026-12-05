"""
DATABASE DESIGN ENGINE
Demonstrates relational modeling, normalization, relationships,
constraints, indexes, transactions, integrity validation and reporting.

Runtime: Python 3.10+
Dependencies: Python standard library only.
"""

from __future__ import annotations

import sqlite3
import logging
from contextlib import contextmanager
from dataclasses import dataclass
from decimal import Decimal
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("database_design")


class DatabaseError(Exception):
    """Base exception for database operations."""


class ValidationError(DatabaseError):
    """Raised when input violates domain validation."""


class IntegrityError(DatabaseError):
    """Raised when relational integrity is violated."""


@dataclass(frozen=True)
class Customer:
    name: str
    email: str


@dataclass(frozen=True)
class Product:
    name: str
    price: Decimal
    stock: int


@dataclass(frozen=True)
class OrderItem:
    product_id: int
    quantity: int


class Database:
    def __init__(self, database_path: str = ":memory:"):
        self.connection = sqlite3.connect(
            database_path,
            isolation_level=None
        )
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self.create_schema()

    def create_schema(self) -> None:
        """Create normalized tables and performance indexes."""

        statements = [
            """
            CREATE TABLE IF NOT EXISTS customers (
                customer_id INTEGER PRIMARY KEY,
                name TEXT NOT NULL
                    CHECK(length(trim(name)) BETWEEN 2 AND 100),
                email TEXT NOT NULL COLLATE NOCASE UNIQUE,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS categories (
                category_id INTEGER PRIMARY KEY,
                category_name TEXT NOT NULL UNIQUE
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS products (
                product_id INTEGER PRIMARY KEY,
                category_id INTEGER NOT NULL,
                product_name TEXT NOT NULL,
                price NUMERIC NOT NULL CHECK(price >= 0),
                stock INTEGER NOT NULL CHECK(stock >= 0),
                FOREIGN KEY(category_id)
                    REFERENCES categories(category_id)
                    ON DELETE RESTRICT,
                UNIQUE(category_id, product_name)
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS orders (
                order_id INTEGER PRIMARY KEY,
                customer_id INTEGER NOT NULL,
                order_date TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                status TEXT NOT NULL DEFAULT 'PENDING'
                    CHECK(status IN (
                        'PENDING', 'CONFIRMED',
                        'SHIPPED', 'CANCELLED'
                    )),
                FOREIGN KEY(customer_id)
                    REFERENCES customers(customer_id)
                    ON DELETE RESTRICT
            )
            """,
            """
            CREATE TABLE IF NOT EXISTS order_items (
                order_id INTEGER NOT NULL,
                product_id INTEGER NOT NULL,
                quantity INTEGER NOT NULL CHECK(quantity > 0),
                unit_price NUMERIC NOT NULL CHECK(unit_price >= 0),
                PRIMARY KEY(order_id, product_id),
                FOREIGN KEY(order_id)
                    REFERENCES orders(order_id)
                    ON DELETE CASCADE,
                FOREIGN KEY(product_id)
                    REFERENCES products(product_id)
                    ON DELETE RESTRICT
            )
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_products_category
            ON products(category_id)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_orders_customer_date
            ON orders(customer_id, order_date DESC)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_orders_status
            ON orders(status)
            """,
            """
            CREATE INDEX IF NOT EXISTS idx_order_items_product
            ON order_items(product_id)
            """,
            """
            CREATE VIEW IF NOT EXISTS order_summary AS
            SELECT
                o.order_id,
                c.customer_id,
                c.name AS customer_name,
                o.status,
                COUNT(oi.product_id) AS product_lines,
                COALESCE(
                    SUM(oi.quantity * oi.unit_price), 0
                ) AS total_amount
            FROM orders o
            JOIN customers c
                ON c.customer_id = o.customer_id
            LEFT JOIN order_items oi
                ON oi.order_id = o.order_id
            GROUP BY
                o.order_id, c.customer_id, c.name, o.status
            """
        ]

        for statement in statements:
            self.connection.execute(statement)

        logger.info("Database schema initialized")

    @contextmanager
    def transaction(self):
        """
        Atomic transaction with rollback on failure.
        Nested transactions are intentionally not supported.
        """
        if self.connection.in_transaction:
            raise DatabaseError("Nested transactions are not supported")

        self.connection.execute("BEGIN IMMEDIATE")

        try:
            yield self.connection
            self.connection.commit()
        except Exception:
            self.connection.rollback()
            raise

    @staticmethod
    def validate_email(email: str) -> None:
        if (
            not isinstance(email, str)
            or len(email) > 254
            or email.count("@") != 1
            or any(ch.isspace() for ch in email)
            or "." not in email.split("@")[-1]
        ):
            raise ValidationError("Invalid email address")

    def add_customer(self, customer: Customer) -> int:
        self.validate_email(customer.email)

        try:
            cursor = self.connection.execute(
                """
                INSERT INTO customers(name, email)
                VALUES (?, ?)
                """,
                (customer.name.strip(), customer.email.strip())
            )
            return cursor.lastrowid
        except sqlite3.IntegrityError as exc:
            raise IntegrityError(str(exc)) from exc

    def add_category(self, name: str) -> int:
        if not name or not name.strip():
            raise ValidationError("Category name is required")

        cursor = self.connection.execute(
            "INSERT INTO categories(category_name) VALUES (?)",
            (name.strip(),)
        )
        return cursor.lastrowid

    def add_product(self, product: Product, category_id: int) -> int:
        if product.price < 0 or product.stock < 0:
            raise ValidationError("Price and stock cannot be negative")

        if not product.name.strip():
            raise ValidationError("Product name is required")

        cursor = self.connection.execute(
            """
            INSERT INTO products(
                category_id, product_name, price, stock
            )
            VALUES (?, ?, ?, ?)
            """,
            (
                category_id,
                product.name.strip(),
                str(product.price),
                product.stock
            )
        )
        return cursor.lastrowid

    def create_order(
        self,
        customer_id: int,
        items: list[OrderItem]
    ) -> int:
        if not items:
            raise ValidationError("An order must contain at least one item")

        # Reject duplicate product entries instead of silently overwriting.
        product_ids = [item.product_id for item in items]

        if len(product_ids) != len(set(product_ids)):
            raise ValidationError("Duplicate products in order")

        with self.transaction() as connection:
            order_cursor = connection.execute(
                """
                INSERT INTO orders(customer_id)
                VALUES (?)
                """,
                (customer_id,)
            )
            order_id = order_cursor.lastrowid

            for item in items:
                if item.quantity <= 0:
                    raise ValidationError("Quantity must be positive")

                product = connection.execute(
                    """
                    SELECT price, stock
                    FROM products
                    WHERE product_id = ?
                    """,
                    (item.product_id,)
                ).fetchone()

                if product is None:
                    raise ValidationError(
                        f"Product {item.product_id} does not exist"
                    )

                if product["stock"] < item.quantity:
                    raise ValidationError(
                        f"Insufficient stock for product {item.product_id}"
                    )

                # Preserve the agreed unit price in the order record.
                connection.execute(
                    """
                    INSERT INTO order_items(
                        order_id, product_id, quantity, unit_price
                    )
                    VALUES (?, ?, ?, ?)
                    """,
                    (
                        order_id,
                        item.product_id,
                        item.quantity,
                        product["price"]
                    )
                )

                connection.execute(
                    """
                    UPDATE products
                    SET stock = stock - ?
                    WHERE product_id = ?
                    """,
                    (item.quantity, item.product_id)
                )

            return order_id

    def change_order_status(self, order_id: int, new_status: str) -> None:
        allowed = {
            "PENDING": {"CONFIRMED", "CANCELLED"},
            "CONFIRMED": {"SHIPPED", "CANCELLED"},
            "SHIPPED": set(),
            "CANCELLED": set()
        }

        if new_status not in allowed:
            raise ValidationError("Unknown order status")

        with self.transaction() as connection:
            row = connection.execute(
                "SELECT status FROM orders WHERE order_id = ?",
                (order_id,)
            ).fetchone()

            if row is None:
                raise ValidationError("Order does not exist")

            current = row["status"]

            if new_status not in allowed[current]:
                raise ValidationError(
                    f"Invalid transition: {current} -> {new_status}"
                )

            if new_status == "CANCELLED":
                items = connection.execute(
                    """
                    SELECT product_id, quantity
                    FROM order_items
                    WHERE order_id = ?
                    """,
                    (order_id,)
                ).fetchall()

                for item in items:
                    connection.execute(
                        """
                        UPDATE products
                        SET stock = stock + ?
                        WHERE product_id = ?
                        """,
                        (item["quantity"], item["product_id"])
                    )

            connection.execute(
                """
                UPDATE orders
                SET status = ?
                WHERE order_id = ?
                """,
                (new_status, order_id)
            )

    def get_order(self, order_id: int) -> Optional[dict]:
        row = self.connection.execute(
            "SELECT * FROM order_summary WHERE order_id = ?",
            (order_id,)
        ).fetchone()

        return dict(row) if row else None

    def customer_report(self) -> list[dict]:
        rows = self.connection.execute(
            """
            SELECT
                c.customer_id,
                c.name,
                COUNT(o.order_id) AS order_count,
                COALESCE(
                    SUM(oi.quantity * oi.unit_price), 0
                ) AS lifetime_value
            FROM customers c
            LEFT JOIN orders o
                ON o.customer_id = c.customer_id
            LEFT JOIN order_items oi
                ON oi.order_id = o.order_id
            GROUP BY c.customer_id, c.name
            ORDER BY lifetime_value DESC
            """
        ).fetchall()

        return [dict(row) for row in rows]

    def check_integrity(self) -> list[dict]:
        result = self.connection.execute(
            "PRAGMA foreign_key_check"
        ).fetchall()

        return [dict(row) for row in result]

    def explain_order_lookup(self) -> list[dict]:
        rows = self.connection.execute(
            """
            EXPLAIN QUERY PLAN
            SELECT *
            FROM orders
            WHERE customer_id = ?
            ORDER BY order_date DESC
            """,
            (1,)
        ).fetchall()

        return [dict(row) for row in rows]

    def close(self) -> None:
        self.connection.close()


def demonstrate() -> None:
    db = Database()

    try:
        category_id = db.add_category("Electronics")

        customer_id = db.add_customer(
            Customer("Atul Pandey", "atul@example.com")
        )

        laptop_id = db.add_product(
            Product("Business Laptop", Decimal("65000.00"), 10),
            category_id
        )

        mouse_id = db.add_product(
            Product("Wireless Mouse", Decimal("1200.00"), 25),
            category_id
        )

        order_id = db.create_order(
            customer_id,
            [
                OrderItem(laptop_id, 1),
                OrderItem(mouse_id, 2)
            ]
        )

        print("\nORDER CREATED")
        print(db.get_order(order_id))

        db.change_order_status(order_id, "CONFIRMED")

        print("\nCUSTOMER REPORT")
        for record in db.customer_report():
            print(record)

        print("\nINTEGRITY CHECK")
        print(db.check_integrity())

        print("\nINDEX QUERY PLAN")
        for row in db.explain_order_lookup():
            print(row)

        # An invalid operation must not leave partial database changes.
        try:
            db.create_order(
                customer_id,
                [OrderItem(laptop_id, 1000)]
            )
        except ValidationError as exc:
            print("\nEXPECTED TRANSACTION FAILURE:", exc)

        print("\nSTOCK AFTER FAILED TRANSACTION")
        row = db.connection.execute(
            "SELECT stock FROM products WHERE product_id = ?",
            (laptop_id,)
        ).fetchone()
        print(row["stock"])

        # Demonstrate rejection of an invalid state transition.
        try:
            db.change_order_status(order_id, "PENDING")
        except ValidationError as exc:
            print("\nEXPECTED STATE VALIDATION FAILURE:", exc)

        assert db.check_integrity() == []
        logger.info("All database integrity checks passed")

    finally:
        db.close()


if __name__ == "__main__":
    demonstrate()
