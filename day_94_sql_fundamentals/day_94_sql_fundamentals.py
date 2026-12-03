"""
SQL FUNDAMENTALS
Demonstrates SELECT, INSERT, UPDATE, DELETE, WHERE, ORDER BY, and GROUP BY.

Uses SQLite from Python's standard library.
Run: python sql_fundamentals.py
"""

import sqlite3
from dataclasses import dataclass
from decimal import Decimal
from typing import Optional


DATABASE = ":memory:"


@dataclass(frozen=True)
class Product:
    name: str
    category: str
    price: float
    stock: int


class DatabaseError(Exception):
    """Raised when a database operation fails."""


class ProductDatabase:
    def __init__(self, database: str = DATABASE):
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.create_tables()

    def create_tables(self) -> None:
        """Create the relational database structure."""
        with self.connection:
            self.connection.execute("""
                CREATE TABLE IF NOT EXISTS categories (
                    category_id INTEGER PRIMARY KEY,
                    category_name TEXT NOT NULL UNIQUE
                )
            """)

            self.connection.execute("""
                CREATE TABLE IF NOT EXISTS products (
                    product_id INTEGER PRIMARY KEY AUTOINCREMENT,
                    product_name TEXT NOT NULL,
                    category_id INTEGER NOT NULL,
                    price NUMERIC NOT NULL CHECK(price >= 0),
                    stock INTEGER NOT NULL CHECK(stock >= 0),
                    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    FOREIGN KEY(category_id)
                        REFERENCES categories(category_id)
                )
            """)

    def insert_category(self, name: str) -> int:
        """INSERT: Add a category."""
        if not name or not name.strip():
            raise ValueError("Category name cannot be empty.")

        with self.connection:
            cursor = self.connection.execute(
                "INSERT INTO categories(category_name) VALUES (?)",
                (name.strip(),)
            )
            return cursor.lastrowid

    def insert_product(self, product: Product) -> int:
        """INSERT: Add a product using parameterized SQL."""
        if not product.name.strip():
            raise ValueError("Product name cannot be empty.")

        if product.price < 0 or product.stock < 0:
            raise ValueError("Price and stock cannot be negative.")

        with self.connection:
            cursor = self.connection.execute("""
                INSERT INTO products
                    (product_name, category_id, price, stock)
                VALUES (?, ?, ?, ?)
            """, (
                product.name.strip(),
                self.get_category_id(product.category),
                product.price,
                product.stock
            ))
            return cursor.lastrowid

    def get_category_id(self, category: str) -> int:
        """Retrieve a category identifier."""
        row = self.connection.execute("""
            SELECT category_id
            FROM categories
            WHERE category_name = ?
        """, (category,)).fetchone()

        if row is None:
            raise ValueError(f"Unknown category: {category}")

        return row["category_id"]

    def select_all(self) -> list:
        """SELECT: Retrieve every product."""
        return self.connection.execute("""
            SELECT product_id, product_name, price, stock
            FROM products
        """).fetchall()

    def select_with_category(self) -> list:
        """SELECT with JOIN: Retrieve related category information."""
        return self.connection.execute("""
            SELECT
                p.product_id,
                p.product_name,
                c.category_name,
                p.price,
                p.stock
            FROM products AS p
            INNER JOIN categories AS c
                ON p.category_id = c.category_id
            ORDER BY p.product_id
        """).fetchall()

    def filter_products(
        self,
        minimum_price: float = 0,
        maximum_price: Optional[float] = None,
        minimum_stock: int = 0
    ) -> list:
        """WHERE: Filter records using multiple conditions."""
        if minimum_price < 0 or minimum_stock < 0:
            raise ValueError("Filter values cannot be negative.")

        if maximum_price is not None and maximum_price < minimum_price:
            raise ValueError("Maximum price cannot be below minimum price.")

        sql = """
            SELECT product_id, product_name, price, stock
            FROM products
            WHERE price >= ?
              AND stock >= ?
        """
        parameters = [minimum_price, minimum_stock]

        if maximum_price is not None:
            sql += " AND price <= ?"
            parameters.append(maximum_price)

        return self.connection.execute(sql, parameters).fetchall()

    def order_products(self, descending: bool = False) -> list:
        """ORDER BY: Sort products by price."""
        direction = "DESC" if descending else "ASC"

        return self.connection.execute(f"""
            SELECT product_name, price, stock
            FROM products
            ORDER BY price {direction}, product_name ASC
        """).fetchall()

    def group_by_category(self) -> list:
        """GROUP BY: Calculate category-level statistics."""
        return self.connection.execute("""
            SELECT
                c.category_name,
                COUNT(p.product_id) AS product_count,
                COALESCE(SUM(p.stock), 0) AS total_stock,
                COALESCE(ROUND(AVG(p.price), 2), 0) AS average_price,
                COALESCE(SUM(p.price * p.stock), 0) AS inventory_value
            FROM categories AS c
            LEFT JOIN products AS p
                ON c.category_id = p.category_id
            GROUP BY c.category_id, c.category_name
            ORDER BY inventory_value DESC
        """).fetchall()

    def update_stock(self, product_id: int, new_stock: int) -> int:
        """UPDATE: Modify an existing product."""
        if new_stock < 0:
            raise ValueError("Stock cannot be negative.")

        with self.connection:
            cursor = self.connection.execute("""
                UPDATE products
                SET stock = ?
                WHERE product_id = ?
            """, (new_stock, product_id))

            if cursor.rowcount == 0:
                raise ValueError("Product does not exist.")

            return cursor.rowcount

    def increase_price(self, product_id: int, percentage: float) -> int:
        """UPDATE: Apply a percentage price increase."""
        if percentage < 0:
            raise ValueError("Percentage cannot be negative.")

        with self.connection:
            cursor = self.connection.execute("""
                UPDATE products
                SET price = ROUND(price * (1 + ? / 100.0), 2)
                WHERE product_id = ?
            """, (percentage, product_id))

            if cursor.rowcount == 0:
                raise ValueError("Product does not exist.")

            return cursor.rowcount

    def delete_product(self, product_id: int) -> int:
        """DELETE: Remove a specific product."""
        with self.connection:
            cursor = self.connection.execute("""
                DELETE FROM products
                WHERE product_id = ?
            """, (product_id,))

            if cursor.rowcount == 0:
                raise ValueError("Product does not exist.")

            return cursor.rowcount

    def delete_out_of_stock(self) -> int:
        """DELETE: Remove products with zero stock."""
        with self.connection:
            cursor = self.connection.execute("""
                DELETE FROM products
                WHERE stock = 0
            """)
            return cursor.rowcount

    def transaction_example(self) -> None:
        """Demonstrate atomic transaction handling."""
        try:
            with self.connection:
                self.connection.execute("""
                    UPDATE products
                    SET stock = stock - 1
                    WHERE product_id = 1 AND stock > 0
                """)

                self.connection.execute("""
                    INSERT INTO products
                        (product_name, category_id, price, stock)
                    VALUES (?, ?, ?, ?)
                """, (
                    "Transaction Sample",
                    self.get_category_id("Electronics"),
                    100,
                    5
                ))

        except sqlite3.Error as error:
            raise DatabaseError(
                f"Transaction rolled back: {error}"
            ) from error

    def explain_query(self) -> list:
        """Inspect the query execution plan."""
        return self.connection.execute("""
            EXPLAIN QUERY PLAN
            SELECT product_name, price
            FROM products
            WHERE price >= 500
            ORDER BY price DESC
        """).fetchall()

    def close(self) -> None:
        self.connection.close()


def print_rows(title: str, rows: list) -> None:
    print(f"\n{'=' * 65}")
    print(title)
    print("=" * 65)

    if not rows:
        print("No records found.")
        return

    for row in rows:
        print(dict(row))


def main() -> None:
    database = ProductDatabase()

    try:
        print("SQL FUNDAMENTALS: PRODUCT DATABASE")

        # INSERT
        for category in ("Electronics", "Furniture", "Stationery"):
            database.insert_category(category)

        products = [
            Product("Laptop", "Electronics", 65000, 12),
            Product("Smartphone", "Electronics", 35000, 25),
            Product("Monitor", "Electronics", 18000, 8),
            Product("Office Chair", "Furniture", 8500, 15),
            Product("Office Desk", "Furniture", 12000, 7),
            Product("Notebook", "Stationery", 120, 100),
            Product("Pen", "Stationery", 25, 0),
        ]

        for product in products:
            database.insert_product(product)

        print_rows("1. SELECT: ALL PRODUCTS", database.select_all())

        # SELECT with JOIN
        print_rows(
            "2. SELECT WITH JOIN",
            database.select_with_category()
        )

        # WHERE
        print_rows(
            "3. WHERE: PRODUCTS COSTING AT LEAST 10000",
            database.filter_products(minimum_price=10000)
        )

        # Multiple WHERE conditions
        print_rows(
            "4. WHERE: PRICE AND STOCK CONDITIONS",
            database.filter_products(
                minimum_price=1000,
                maximum_price=50000,
                minimum_stock=10
            )
        )

        # ORDER BY
        print_rows(
            "5. ORDER BY: PRICE ASCENDING",
            database.order_products()
        )

        print_rows(
            "6. ORDER BY: PRICE DESCENDING",
            database.order_products(descending=True)
        )

        # GROUP BY
        print_rows(
            "7. GROUP BY: CATEGORY STATISTICS",
            database.group_by_category()
        )

        # UPDATE
        database.update_stock(1, 20)
        print_rows(
            "8. UPDATE: LAPTOP STOCK",
            database.select_all()
        )

        database.increase_price(2, 10)
        print_rows(
            "9. UPDATE: SMARTPHONE PRICE INCREASE",
            database.filter_products(minimum_price=30000)
        )

        # DELETE
        database.delete_product(5)
        print_rows(
            "10. DELETE: OFFICE DESK",
            database.select_with_category()
        )

        # Transaction
        database.transaction_example()
        print_rows(
            "11. TRANSACTION: UPDATED DATABASE",
            database.select_all()
        )

        # Query plan
        print_rows(
            "12. QUERY EXECUTION PLAN",
            database.explain_query()
        )

        # Edge cases
        print("\n13. VALIDATION TESTS")

        try:
            database.insert_product(
                Product("Invalid Product", "Electronics", -100, 5)
            )
        except ValueError as error:
            print("Invalid price:", error)

        try:
            database.update_stock(9999, 10)
        except ValueError as error:
            print("Missing record:", error)

        try:
            database.filter_products(
                minimum_price=1000,
                maximum_price=500
            )
        except ValueError as error:
            print("Invalid filter:", error)

        print("\nAll database operations completed.")

    except (sqlite3.Error, ValueError, DatabaseError) as error:
        print(f"Database operation failed: {error}")

    finally:
        database.close()


if __name__ == "__main__":
    main()
