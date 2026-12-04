#!/usr/bin/env python3
"""
Advanced SQL: JOINs, Subqueries, CTEs, Window Functions, and Views.

A self-contained relational analytics simulation using SQLite.
Demonstrates relational modeling, multi-table joins, correlated
subqueries, recursive CTEs, window functions, views, transactions,
indexes, parameterized queries, and automated validation.
"""

from __future__ import annotations

import sqlite3
import logging
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any, Sequence


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("advanced_sql")


@dataclass(frozen=True)
class QueryResult:
    title: str
    columns: tuple[str, ...]
    rows: tuple[tuple[Any, ...], ...]

    def display(self) -> None:
        print(f"\n{'=' * 75}")
        print(self.title)
        print("=" * 75)

        if not self.rows:
            print("No records found.")
            return

        widths = [
            max(
                len(str(self.columns[i])),
                *(len(str(row[i])) for row in self.rows)
            )
            for i in range(len(self.columns))
        ]

        print(" | ".join(
            self.columns[i].ljust(widths[i])
            for i in range(len(self.columns))
        ))
        print("-+-".join("-" * width for width in widths))

        for row in self.rows:
            print(" | ".join(
                str(value).ljust(widths[i])
                for i, value in enumerate(row)
            ))


class AdvancedSQLLab:
    """Manage an analytical database and execute advanced SQL queries."""

    def __init__(self, database: str = ":memory:"):
        self.connection = sqlite3.connect(database)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self.create_schema()
        self.load_sample_data()
        self.create_indexes()
        self.create_views()

    @contextmanager
    def transaction(self):
        """Commit all operations together or roll them back."""
        try:
            with self.connection:
                yield
        except sqlite3.Error:
            logger.exception("Database transaction failed.")
            raise

    def execute(
        self,
        sql: str,
        parameters: Sequence[Any] = ()
    ) -> QueryResult:
        """Execute parameterized SQL and return structured results."""
        cursor = self.connection.execute(sql, parameters)

        if cursor.description is None:
            return QueryResult("Command executed", (), ())

        columns = tuple(item[0] for item in cursor.description)
        rows = tuple(
            tuple(row)
            for row in cursor.fetchall()
        )

        return QueryResult("SQL Query Result", columns, rows)

    def create_schema(self) -> None:
        schema = """
        CREATE TABLE departments (
            department_id INTEGER PRIMARY KEY,
            department_name TEXT NOT NULL UNIQUE,
            location TEXT NOT NULL
        );

        CREATE TABLE employees (
            employee_id INTEGER PRIMARY KEY,
            employee_name TEXT NOT NULL,
            email TEXT NOT NULL UNIQUE,
            department_id INTEGER,
            manager_id INTEGER,
            salary NUMERIC NOT NULL CHECK(salary > 0),
            hire_date TEXT NOT NULL,
            FOREIGN KEY(department_id)
                REFERENCES departments(department_id),
            FOREIGN KEY(manager_id)
                REFERENCES employees(employee_id)
        );

        CREATE TABLE projects (
            project_id INTEGER PRIMARY KEY,
            project_name TEXT NOT NULL UNIQUE,
            department_id INTEGER NOT NULL,
            budget NUMERIC NOT NULL CHECK(budget >= 0),
            status TEXT NOT NULL CHECK(
                status IN ('ACTIVE', 'COMPLETED', 'ON_HOLD')
            ),
            FOREIGN KEY(department_id)
                REFERENCES departments(department_id)
        );

        CREATE TABLE employee_projects (
            employee_id INTEGER NOT NULL,
            project_id INTEGER NOT NULL,
            assigned_date TEXT NOT NULL,
            hours_worked NUMERIC NOT NULL DEFAULT 0
                CHECK(hours_worked >= 0),
            PRIMARY KEY(employee_id, project_id),
            FOREIGN KEY(employee_id)
                REFERENCES employees(employee_id),
            FOREIGN KEY(project_id)
                REFERENCES projects(project_id)
        );

        CREATE TABLE salary_history (
            history_id INTEGER PRIMARY KEY,
            employee_id INTEGER NOT NULL,
            salary NUMERIC NOT NULL CHECK(salary > 0),
            effective_date TEXT NOT NULL,
            FOREIGN KEY(employee_id)
                REFERENCES employees(employee_id)
        );
        """

        with self.transaction():
            self.connection.executescript(schema)

    def load_sample_data(self) -> None:
        departments = [
            (1, "Engineering", "Bangalore"),
            (2, "Data Science", "Hyderabad"),
            (3, "Finance", "Mumbai"),
            (4, "Cybersecurity", "Delhi"),
            (5, "Research", "Pune"),
        ]

        employees = [
            (101, "Ananya", "ananya@example.com", 1, None, 150000, "2020-01-15"),
            (102, "Rahul", "rahul@example.com", 1, 101, 110000, "2021-03-10"),
            (103, "Priya", "priya@example.com", 2, None, 145000, "2019-06-20"),
            (104, "Arjun", "arjun@example.com", 2, 103, 95000, "2022-02-11"),
            (105, "Neha", "neha@example.com", 3, None, 125000, "2020-08-01"),
            (106, "Vikram", "vikram@example.com", 4, None, 160000, "2018-04-12"),
            (107, "Meera", "meera@example.com", 1, 101, 110000, "2023-01-09"),
            (108, "Karan", "karan@example.com", None, None, 80000, "2024-05-01"),
        ]

        projects = [
            (201, "Cloud Platform", 1, 500000, "ACTIVE"),
            (202, "Predictive Analytics", 2, 350000, "ACTIVE"),
            (203, "Financial Audit", 3, 200000, "COMPLETED"),
            (204, "Threat Detection", 4, 450000, "ACTIVE"),
            (205, "Quantum Research", 5, 600000, "ON_HOLD"),
        ]

        assignments = [
            (101, 201, "2024-01-01", 320),
            (102, 201, "2024-02-01", 250),
            (107, 201, "2024-03-01", 180),
            (103, 202, "2024-01-15", 400),
            (104, 202, "2024-02-15", 210),
            (105, 203, "2024-01-10", 160),
            (106, 204, "2024-01-20", 350),
        ]

        history = [
            (1, 101, 130000, "2022-01-01"),
            (2, 101, 150000, "2024-01-01"),
            (3, 102, 90000, "2022-01-01"),
            (4, 102, 110000, "2024-01-01"),
            (5, 103, 120000, "2022-01-01"),
            (6, 103, 145000, "2024-01-01"),
        ]

        with self.transaction():
            self.connection.executemany(
                "INSERT INTO departments VALUES (?, ?, ?)",
                departments
            )
            self.connection.executemany(
                "INSERT INTO employees VALUES (?, ?, ?, ?, ?, ?, ?)",
                employees
            )
            self.connection.executemany(
                "INSERT INTO projects VALUES (?, ?, ?, ?, ?)",
                projects
            )
            self.connection.executemany(
                "INSERT INTO employee_projects VALUES (?, ?, ?, ?)",
                assignments
            )
            self.connection.executemany(
                "INSERT INTO salary_history VALUES (?, ?, ?, ?)",
                history
            )

    def create_indexes(self) -> None:
        indexes = [
            "CREATE INDEX idx_employees_department ON employees(department_id)",
            "CREATE INDEX idx_employees_manager ON employees(manager_id)",
            "CREATE INDEX idx_projects_department ON projects(department_id)",
            "CREATE INDEX idx_assignments_project ON employee_projects(project_id)",
            "CREATE INDEX idx_salary_history_employee_date ON salary_history(employee_id, effective_date)",
        ]

        with self.transaction():
            for statement in indexes:
                self.connection.execute(statement)

    def create_views(self) -> None:
        """Create reusable analytical views."""
        with self.transaction():
            self.connection.execute("""
                CREATE VIEW employee_department_view AS
                SELECT
                    e.employee_id,
                    e.employee_name,
                    e.salary,
                    d.department_name,
                    d.location
                FROM employees e
                LEFT JOIN departments d
                    ON e.department_id = d.department_id
            """)

            self.connection.execute("""
                CREATE VIEW department_salary_summary AS
                SELECT
                    d.department_id,
                    d.department_name,
                    COUNT(e.employee_id) AS employee_count,
                    COALESCE(ROUND(AVG(e.salary), 2), 0) AS average_salary,
                    COALESCE(SUM(e.salary), 0) AS total_salary
                FROM departments d
                LEFT JOIN employees e
                    ON d.department_id = e.department_id
                GROUP BY d.department_id, d.department_name
            """)

    def inner_join(self) -> QueryResult:
        sql = """
            SELECT
                e.employee_name,
                d.department_name,
                e.salary
            FROM employees e
            INNER JOIN departments d
                ON e.department_id = d.department_id
            ORDER BY d.department_name, e.employee_name
        """
        return self.execute(sql)

    def left_join(self) -> QueryResult:
        sql = """
            SELECT
                e.employee_name,
                COALESCE(d.department_name, 'Unassigned') AS department
            FROM employees e
            LEFT JOIN departments d
                ON e.department_id = d.department_id
            ORDER BY e.employee_id
        """
        return self.execute(sql)

    def full_outer_join(self) -> QueryResult:
        """SQLite 3.39+ supports FULL OUTER JOIN."""
        sql = """
            SELECT
                e.employee_name,
                d.department_name
            FROM employees e
            FULL OUTER JOIN departments d
                ON e.department_id = d.department_id
            ORDER BY d.department_name, e.employee_name
        """
        return self.execute(sql)

    def self_join(self) -> QueryResult:
        sql = """
            SELECT
                employee.employee_name AS employee,
                COALESCE(manager.employee_name, 'No Manager') AS manager
            FROM employees employee
            LEFT JOIN employees manager
                ON employee.manager_id = manager.employee_id
            ORDER BY employee.employee_id
        """
        return self.execute(sql)

    def cross_join(self) -> QueryResult:
        sql = """
            SELECT
                d.department_name,
                p.project_name
            FROM departments d
            CROSS JOIN projects p
            WHERE d.department_id = p.department_id
        """
        return self.execute(sql)

    def multi_table_join(self) -> QueryResult:
        sql = """
            SELECT
                e.employee_name,
                d.department_name,
                p.project_name,
                ep.hours_worked
            FROM employees e
            INNER JOIN departments d
                ON e.department_id = d.department_id
            INNER JOIN employee_projects ep
                ON e.employee_id = ep.employee_id
            INNER JOIN projects p
                ON ep.project_id = p.project_id
            ORDER BY e.employee_name
        """
        return self.execute(sql)

    def subquery(self) -> QueryResult:
        """Find employees earning above the organization average."""
        sql = """
            SELECT employee_name, salary
            FROM employees
            WHERE salary > (
                SELECT AVG(salary)
                FROM employees
            )
            ORDER BY salary DESC
        """
        return self.execute(sql)

    def correlated_subquery(self) -> QueryResult:
        """Compare each employee's salary with their department average."""
        sql = """
            SELECT
                e.employee_name,
                d.department_name,
                e.salary
            FROM employees e
            JOIN departments d
                ON e.department_id = d.department_id
            WHERE e.salary > (
                SELECT AVG(e2.salary)
                FROM employees e2
                WHERE e2.department_id = e.department_id
            )
            ORDER BY d.department_name
        """
        return self.execute(sql)

    def exists_subquery(self) -> QueryResult:
        sql = """
            SELECT d.department_name
            FROM departments d
            WHERE EXISTS (
                SELECT 1
                FROM employees e
                WHERE e.department_id = d.department_id
            )
            ORDER BY d.department_name
        """
        return self.execute(sql)

    def not_exists_subquery(self) -> QueryResult:
        sql = """
            SELECT d.department_name
            FROM departments d
            WHERE NOT EXISTS (
                SELECT 1
                FROM employees e
                WHERE e.department_id = d.department_id
            )
        """
        return self.execute(sql)

    def common_table_expression(self) -> QueryResult:
        sql = """
            WITH department_stats AS (
                SELECT
                    department_id,
                    COUNT(*) AS employee_count,
                    AVG(salary) AS average_salary
                FROM employees
                WHERE department_id IS NOT NULL
                GROUP BY department_id
            )
            SELECT
                d.department_name,
                ds.employee_count,
                ROUND(ds.average_salary, 2) AS average_salary
            FROM department_stats ds
            JOIN departments d
                ON ds.department_id = d.department_id
            WHERE ds.average_salary > 100000
            ORDER BY average_salary DESC
        """
        return self.execute(sql)

    def recursive_cte(self) -> QueryResult:
        """Traverse an employee reporting hierarchy."""
        sql = """
            WITH RECURSIVE hierarchy(
                employee_id,
                employee_name,
                manager_id,
                depth,
                reporting_path
            ) AS (
                SELECT
                    employee_id,
                    employee_name,
                    manager_id,
                    0,
                    employee_name
                FROM employees
                WHERE manager_id IS NULL

                UNION ALL

                SELECT
                    e.employee_id,
                    e.employee_name,
                    e.manager_id,
                    h.depth + 1,
                    h.reporting_path || ' -> ' || e.employee_name
                FROM employees e
                JOIN hierarchy h
                    ON e.manager_id = h.employee_id
                WHERE h.depth < 20
            )
            SELECT *
            FROM hierarchy
            ORDER BY depth, employee_id
        """
        return self.execute(sql)

    def window_functions(self) -> QueryResult:
        sql = """
            SELECT
                employee_name,
                department_id,
                salary,
                RANK() OVER (
                    PARTITION BY department_id
                    ORDER BY salary DESC
                ) AS salary_rank,
                DENSE_RANK() OVER (
                    PARTITION BY department_id
                    ORDER BY salary DESC
                ) AS dense_salary_rank,
                ROW_NUMBER() OVER (
                    PARTITION BY department_id
                    ORDER BY salary DESC, employee_id
                ) AS row_number,
                ROUND(
                    AVG(salary) OVER (
                        PARTITION BY department_id
                    ), 2
                ) AS department_average,
                SUM(salary) OVER (
                    PARTITION BY department_id
                    ORDER BY salary DESC, employee_id
                    ROWS BETWEEN UNBOUNDED PRECEDING
                    AND CURRENT ROW
                ) AS running_salary
            FROM employees
            ORDER BY department_id, salary DESC
        """
        return self.execute(sql)

    def lag_lead(self) -> QueryResult:
        sql = """
            SELECT
                employee_id,
                employee_name,
                salary,
                LAG(salary) OVER (
                    ORDER BY salary
                ) AS previous_salary,
                LEAD(salary) OVER (
                    ORDER BY salary
                ) AS next_salary
            FROM employees
            ORDER BY salary
        """
        return self.execute(sql)

    def top_n_per_department(self, limit: int = 2) -> QueryResult:
        if not 1 <= limit <= 100:
            raise ValueError("Limit must be between 1 and 100.")

        sql = """
            WITH ranked_employees AS (
                SELECT
                    employee_name,
                    department_id,
                    salary,
                    ROW_NUMBER() OVER (
                        PARTITION BY department_id
                        ORDER BY salary DESC, employee_id
                    ) AS position
                FROM employees
                WHERE department_id IS NOT NULL
            )
            SELECT
                employee_name,
                department_id,
                salary,
                position
            FROM ranked_employees
            WHERE position <= ?
            ORDER BY department_id, position
        """
        return self.execute(sql, (limit,))

    def view_query(self) -> QueryResult:
        return self.execute("""
            SELECT *
            FROM department_salary_summary
            ORDER BY average_salary DESC
        """)

    def filtered_view_query(self, minimum_salary: float) -> QueryResult:
        if minimum_salary < 0:
            raise ValueError("Salary threshold cannot be negative.")

        return self.execute(
            """
            SELECT *
            FROM employee_department_view
            WHERE salary >= ?
            ORDER BY salary DESC
            """,
            (minimum_salary,)
        )

    def conditional_aggregation(self) -> QueryResult:
        sql = """
            SELECT
                d.department_name,
                COUNT(e.employee_id) AS total_employees,
                SUM(
                    CASE WHEN e.salary >= 120000
                         THEN 1 ELSE 0 END
                ) AS high_salary_employees,
                SUM(
                    CASE WHEN e.salary < 100000
                         THEN 1 ELSE 0 END
                ) AS lower_salary_employees
            FROM departments d
            LEFT JOIN employees e
                ON d.department_id = e.department_id
            GROUP BY d.department_id, d.department_name
            ORDER BY d.department_name
        """
        return self.execute(sql)

    def explain_query_plan(self) -> QueryResult:
        return self.execute("""
            EXPLAIN QUERY PLAN
            SELECT employee_name, salary
            FROM employees
            WHERE department_id = ?
            ORDER BY salary DESC
        """, (1,))

    def safe_employee_search(self, name: str) -> QueryResult:
        if not isinstance(name, str) or len(name) > 100:
            raise ValueError("Invalid employee search term.")

        return self.execute(
            """
            SELECT employee_id, employee_name, salary
            FROM employees
            WHERE employee_name LIKE ?
            ORDER BY employee_name
            """,
            (f"%{name}%",)
        )

    def update_salary(self, employee_id: int, new_salary: float) -> None:
        if employee_id <= 0 or new_salary <= 0:
            raise ValueError("Employee ID and salary must be positive.")

        with self.transaction():
            cursor = self.connection.execute(
                """
                UPDATE employees
                SET salary = ?
                WHERE employee_id = ?
                """,
                (new_salary, employee_id)
            )

            if cursor.rowcount != 1:
                raise ValueError("Employee does not exist.")

    def run_assertions(self) -> None:
        assert len(self.inner_join().rows) == 7
        assert len(self.left_join().rows) == 8
        assert len(self.not_exists_subquery().rows) == 1
        assert len(self.recursive_cte().rows) == 7

        result = self.execute(
            "SELECT COUNT(*) FROM employees"
        )
        assert result.rows[0][0] == 8

        try:
            self.execute(
                "INSERT INTO employees VALUES (?, ?, ?, ?, ?, ?, ?)",
                (999, "Invalid", "ananya@example.com", 1, None, 50000, "2025-01-01")
            )
            raise AssertionError("Unique constraint was not enforced.")
        except sqlite3.IntegrityError:
            logger.info("Unique constraint validation passed.")

        try:
            self.top_n_per_department(0)
            raise AssertionError("Invalid ranking limit was accepted.")
        except ValueError:
            logger.info("Input validation passed.")

        logger.info("All automated assertions passed.")

    def run(self) -> None:
        operations = [
            ("INNER JOIN", self.inner_join),
            ("LEFT JOIN", self.left_join),
            ("FULL OUTER JOIN", self.full_outer_join),
            ("SELF JOIN", self.self_join),
            ("CROSS JOIN", self.cross_join),
            ("MULTI-TABLE JOIN", self.multi_table_join),
            ("SCALAR SUBQUERY", self.subquery),
            ("CORRELATED SUBQUERY", self.correlated_subquery),
            ("EXISTS SUBQUERY", self.exists_subquery),
            ("NOT EXISTS SUBQUERY", self.not_exists_subquery),
            ("COMMON TABLE EXPRESSION", self.common_table_expression),
            ("RECURSIVE CTE", self.recursive_cte),
            ("WINDOW FUNCTIONS", self.window_functions),
            ("LAG AND LEAD", self.lag_lead),
            ("TOP TWO EMPLOYEES", self.top_n_per_department),
            ("VIEW", self.view_query),
            ("CONDITIONAL AGGREGATION", self.conditional_aggregation),
            ("QUERY EXECUTION PLAN", self.explain_query_plan),
        ]

        for title, operation in operations:
            result = operation()
            result.display()
            print(f"Rows returned: {len(result.rows)}")

        self.safe_employee_search("An").display()
        self.filtered_view_query(120000).display()

        self.update_salary(102, 115000)

        print("\nSalary update completed.")
        self.run_assertions()

    def close(self) -> None:
        self.connection.close()


def main() -> None:
    lab = AdvancedSQLLab()

    try:
        lab.run()
    except (sqlite3.Error, ValueError, AssertionError):
        logger.exception("Advanced SQL lab terminated due to an error.")
        raise
    finally:
        lab.close()


if __name__ == "__main__":
    main()
