# Advanced SQL: JOINs, Subqueries, CTEs, Window Functions, and Views

## 1. Technical Scope

This project implements an enterprise relational analytics environment using five programming and database technologies.

The central domain is an organization's workforce and project-management system. Its relational model contains departments, employees, reporting relationships, projects, employee assignments, and salary history.

The implementation examines five important areas of advanced SQL:

| Area | Primary purpose |
|---|---|
| JOINs | Combine related records from multiple relations |
| Subqueries | Use the results of one query within another query |
| Common Table Expressions | Define named intermediate relations |
| Window Functions | Calculate analytical values across related rows |
| Views | Provide reusable database query interfaces |

The PostgreSQL implementation provides the complete relational database workflow. Python demonstrates SQL execution through SQLite. JavaScript implements a relational query-processing model. C++17 develops an analytical processing engine. Java 17 presents an enterprise-oriented domain and service architecture.

## 2. Relational Database Design

The database contains five principal tables.

### 2.1 Departments

The `departments` table represents organizational units.

| Column | Purpose |
|---|---|
| department_id | Primary key |
| department_name | Unique department name |
| location | Department location |
| created_at | Record creation timestamp |

A department can contain multiple employees and projects.

### 2.2 Employees

The `employees` table represents organizational personnel.

| Column | Purpose |
|---|---|
| employee_id | Primary key |
| employee_name | Employee name |
| email | Unique email address |
| department_id | Foreign key to departments |
| manager_id | Self-referencing foreign key |
| salary | Positive employee salary |
| employment_status | Active or inactive |
| hire_date | Employment commencement date |

The `manager_id` relationship creates a hierarchical structure within the employee relation.

A nullable `department_id` permits employees who have not yet been assigned to an organizational unit.

### 2.3 Projects

The `projects` table stores project information.

It includes a project identifier, name, department, budget, status, and start date.

The project status is restricted to `ACTIVE`, `COMPLETED`, or `ON_HOLD`.

### 2.4 Employee Projects

The `employee_projects` table implements a many-to-many relationship between employees and projects.

An employee can participate in several projects, while each project can have several employees.

The composite primary key consists of `employee_id` and `project_id`.

### 2.5 Salary History

The `salary_history` table maintains historical salary information.

The combination of employee identifier and effective date is unique. This prevents multiple historical salary records for the same employee on the same effective date.

The current salary belongs to the employee record. Historical salary values belong to the history relation.

## 3. JOINs

A JOIN combines rows from two or more relations using a specified relationship.

The database engine evaluates the join condition to determine which records can be combined.

### 3.1 INNER JOIN

An INNER JOIN returns records that have matching values in both relations.

Example:

`employees` joined with `departments` using `department_id`.

An employee without a department does not appear in the result.

Typical applications include departmental payroll reports and employee-project reporting.

### 3.2 LEFT JOIN

A LEFT JOIN preserves every record from the left relation.

When a matching right-side record does not exist, the right-side columns contain NULL.

The employee reporting query uses this behavior to retain employees without departmental assignments.

This distinction is important when reporting incomplete organizational records.

### 3.3 RIGHT JOIN

A RIGHT JOIN preserves every record from the right relation.

The PostgreSQL implementation uses it to retain all departments, including departments without employees.

A RIGHT JOIN can often be rewritten as a LEFT JOIN by reversing the order of the relations.

### 3.4 FULL OUTER JOIN

A FULL OUTER JOIN retains matching and unmatched records from both relations.

It is useful when identifying incomplete relationships between two datasets.

For example, an organizational reconciliation process can identify employees without departments and departments without employees.

### 3.5 SELF JOIN

A self-join relates one instance of a table to another instance of the same table.

The employee table contains a self-referencing `manager_id`.

Two aliases represent different logical roles:

- `employee` represents the subordinate.
- `manager` represents the reporting manager.

This operation reconstructs direct reporting relationships.

### 3.6 CROSS JOIN

A CROSS JOIN produces a Cartesian product.

For five departments and five projects, the result contains 25 combinations.

The operation is appropriate when every possible combination is required. It can produce unexpectedly large results when applied to large relations.

### 3.7 Multi-Table JOIN

The project reporting query combines four tables:

`employees → employee_projects → projects → departments`

This operation produces a consolidated report containing employee names, departments, projects, and assigned hours.

A multi-table JOIN should use explicit relationship conditions. Incorrect join conditions can create duplicate or inflated records.

## 4. Subqueries

A subquery is a query nested within another SQL statement.

Its result can be used as a scalar value, a collection of values, a Boolean condition, or a derived relation.

### 4.1 Scalar Subquery

A scalar subquery returns one value.

The salary analysis calculates the organization-wide average salary and selects employees whose salary exceeds that value.

The subquery must return no more than one row and one column when used as a scalar expression.

An aggregate without grouping normally produces one row, even when its input relation is empty. The resulting average can still be NULL.

### 4.2 Multi-Row Subquery

An `IN` subquery supplies a collection of values to the outer query.

The project analysis uses department identifiers associated with active projects to filter employees.

This approach separates the identification of qualifying departments from employee retrieval.

### 4.3 Correlated Subquery

A correlated subquery refers to a value from its outer query.

The departmental salary comparison calculates the average salary for the department associated with each outer employee.

Unlike a simple scalar subquery, the inner query depends on the current outer row.

A correlated subquery may require repeated evaluation, although PostgreSQL can transform or optimize suitable query structures.

### 4.4 EXISTS

`EXISTS` tests whether a subquery returns at least one row.

It expresses a Boolean relationship rather than retrieving every matching record.

The department analysis uses `EXISTS` to identify departments containing employees.

### 4.5 NOT EXISTS

`NOT EXISTS` identifies records for which no matching row is available.

It is useful for finding:

- Departments without employees.
- Employees without project assignments.
- Projects without assigned personnel.

`NOT EXISTS` is particularly useful when nullable values could complicate `NOT IN` comparisons.

SQL uses three-valued logic involving TRUE, FALSE, and UNKNOWN. A NULL value in a `NOT IN` subquery can therefore produce unexpected filtering behavior.

## 5. Common Table Expressions

A Common Table Expression is a named query relation introduced using `WITH`.

A CTE improves query organization by separating intermediate calculations from the final retrieval operation.

### 5.1 Basic CTE

The department statistics query calculates:

- Employee count.
- Total salary.
- Average salary.

The final query joins these calculated values to the department table.

This structure makes complex analytical queries easier to understand and maintain.

### 5.2 Multiple CTEs

A SQL statement can contain several CTE definitions.

The organization reporting query uses separate intermediate relations for employee metrics, project metrics, and assignment metrics.

The final statement combines the intermediate results.

This approach avoids joining employees and project assignments directly before aggregation, which could multiply rows and distort salary totals.

### 5.3 Recursive CTE

A recursive CTE references its own result.

It consists of two principal parts:

1. An initial query, called the anchor member.
2. A recursive query that processes previously generated rows.

The employee hierarchy begins with employees who have no manager.

The recursive member finds employees reporting to previously identified employees.

The PostgreSQL implementation tracks visited employee identifiers and limits traversal depth.

These controls help prevent infinite recursion when unexpected hierarchical cycles occur.

Recursive CTEs are useful for organizational hierarchies, category trees, dependency graphs, and other hierarchical structures.

### 5.4 CTE Evaluation

A CTE is a query construct, not necessarily a physically stored intermediate table.

PostgreSQL can inline eligible CTEs or materialize them depending on query structure and optimization decisions.

`MATERIALIZED` and `NOT MATERIALIZED` can influence this behavior when their use is appropriate.

A CTE should not automatically be assumed to improve performance. Its primary benefit is logical organization, although its execution behavior can also affect performance.

## 6. Window Functions

Window functions calculate values using related rows without reducing the result to one row per group.

This distinguishes them from ordinary aggregate queries.

An ordinary `GROUP BY` produces grouped results. A window function preserves the individual records while adding analytical values.

### 6.1 PARTITION BY

`PARTITION BY` divides rows into logical groups.

In the employee salary analysis, each department forms a separate partition.

Window calculations restart independently for each department.

Without `PARTITION BY`, the entire result is treated as one partition.

### 6.2 ORDER BY

The window-level `ORDER BY` determines the logical order in which window calculations operate.

It is separate from the final query's `ORDER BY`.

The final ordering controls displayed records. The window ordering controls the calculation.

### 6.3 ROW_NUMBER

`ROW_NUMBER()` assigns a unique sequential number to each row within its partition.

It is suitable for selecting exactly the first N records from each department.

A secondary ordering column, such as `employee_id`, provides deterministic ordering when salaries are equal.

### 6.4 RANK

`RANK()` assigns the same rank to tied values.

It leaves gaps after tied positions.

For example:

| Salary | RANK |
|---:|---:|
| 150000 | 1 |
| 110000 | 2 |
| 110000 | 2 |
| 95000 | 4 |

### 6.5 DENSE_RANK

`DENSE_RANK()` assigns equal ranks to tied values without leaving gaps.

| Salary | DENSE_RANK |
|---:|---:|
| 150000 | 1 |
| 110000 | 2 |
| 110000 | 2 |
| 95000 | 3 |

The distinction matters when reporting salary positions and selecting the top salary groups.

### 6.6 Aggregate Window Functions

Aggregate functions can operate as window functions.

Examples include:

- `SUM() OVER`
- `AVG() OVER`
- `COUNT() OVER`
- `MIN() OVER`
- `MAX() OVER`

The running salary calculation uses:

`ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW`

This frame includes all preceding rows and the current row.

An explicit frame avoids relying on implicit window-frame behavior.

### 6.7 Moving Average

The moving average uses a frame containing the current row and two preceding rows.

This provides a rolling three-record average within each department.

It is useful for examining ordered historical observations.

### 6.8 LAG and LEAD

`LAG()` retrieves a value from an earlier row.

`LEAD()` retrieves a value from a later row.

The salary comparison calculates the difference between the current salary and the previous salary in the ordered result.

These functions are useful for period-over-period comparisons, trend analysis, and change detection.

### 6.9 FIRST_VALUE and LAST_VALUE

`FIRST_VALUE()` retrieves the first value in a window frame.

`LAST_VALUE()` retrieves the last value in the current frame.

An explicit frame ending in `UNBOUNDED FOLLOWING` ensures that `LAST_VALUE()` refers to the final record of the complete partition rather than merely the current frame's final record.

### 6.10 NTILE

`NTILE(4)` distributes ordered rows into four approximately equal groups.

It can be used for salary quartile analysis.

When the number of rows is not divisible by the requested number of groups, some groups contain one more row than others.

## 7. Views

A view is a named database query that can be referenced as a relation.

A standard view stores its query definition rather than maintaining an independent copy of the result.

### 7.1 Employee Department View

`employee_department_view` combines employee and department information.

It provides a reusable interface for retrieving employee names, salaries, departments, and locations.

It uses a LEFT JOIN to preserve employees without departmental assignments.

### 7.2 Department Salary Summary

`department_salary_summary` calculates departmental salary statistics.

It provides:

- Employee count.
- Total salary.
- Average salary.
- Minimum salary.
- Maximum salary.

The LEFT JOIN preserves departments without employees.

`COALESCE` converts missing aggregate values into appropriate reporting values.

### 7.3 Project Utilization View

`project_utilization_view` combines project details with assignment information.

It provides project budgets, assigned employee counts, and recorded working hours.

The view provides a reusable reporting interface without duplicating the underlying project records.

### 7.4 Standard and Materialized Views

| Property | Standard view | Materialized view |
|---|---|---|
| Stored query definition | Yes | Yes |
| Stored result data | No | Yes |
| Automatically reflects underlying changes | Yes | No |
| Requires refresh | No | Yes |
| Storage requirement | Normally minimal | Requires result storage |

The PostgreSQL script implements standard views.

A materialized view is appropriate when repeated expensive analytical queries justify storing a result that can be refreshed periodically.

## 8. Database Functions and Procedures

The PostgreSQL implementation includes two functions and one stored procedure.

### 8.1 employees_above_salary

This set-returning function accepts a salary threshold and returns qualifying employees.

Input validation prevents negative and NULL thresholds.

The function is marked `STABLE` because it reads database state without modifying it.

### 8.2 department_average_salary

This function calculates the average salary for a requested department.

If no matching employees exist, the aggregate result is NULL.

### 8.3 update_employee_salary

The stored procedure changes an employee's salary and inserts the corresponding salary-history record.

The procedure:

1. Validates its inputs.
2. Locks the selected employee row using `FOR UPDATE`.
3. Confirms that the employee exists.
4. Updates the current salary.
5. Inserts or updates the historical salary record.

The row lock reduces the risk of concurrent transactions overwriting changes without coordination.

The procedure participates in the caller's transaction.

## 9. Triggers and Auditing

The PostgreSQL implementation uses an AFTER UPDATE trigger on the employee salary column.

When the salary changes, the trigger records:

- Employee identifier.
- Previous salary.
- New salary.
- Change timestamp.

The audit table provides a separate record of salary modifications.

The `IS DISTINCT FROM` comparison handles NULL values safely, although the salary column itself is constrained to be non-NULL.

The audit record is part of the same transaction as the salary update. A rollback therefore also reverses the corresponding audit insertion.

For production systems, audit-table permissions, retention, administrative access, and protection against unauthorized modifications require explicit governance.

## 10. Transactions and Data Integrity

The PostgreSQL script demonstrates transactions, savepoints, and row-level locking.

A transaction groups related database operations into one logical unit.

The successful salary update modifies the current employee record and salary history together.

The invalid salary demonstration uses a savepoint and exception handling.

The invalid operation is rejected without leaving a partial salary update.

The database uses several integrity mechanisms:

| Mechanism | Purpose |
|---|---|
| Primary keys | Identify individual records |
| Foreign keys | Enforce valid relationships |
| UNIQUE | Prevent duplicate identifiers and relationships |
| CHECK | Restrict invalid values |
| NOT NULL | Require mandatory information |
| Triggers | Record selected data modifications |
| Transactions | Preserve atomicity |
| Row locks | Coordinate concurrent updates |

## 11. Performance and Query Optimization

Advanced SQL queries can become expensive when relations grow.

The implementations demonstrate several important design decisions.

### 11.1 Indexes

The PostgreSQL database creates indexes on:

- Employee department identifiers.
- Employee manager identifiers.
- Employee salary.
- Employee status and department.
- Project department identifiers.
- Project assignment identifiers.
- Employee salary-history dates.

The employee-project composite primary key also creates a unique index on its key columns.

Indexes can reduce lookup and join costs, but they require storage and increase the work required for data modifications.

An index should be justified by actual query patterns.

### 11.2 JOIN Algorithms

Relational database systems can use different join strategies.

| Join algorithm | General characteristics |
|---|---|
| Nested Loop Join | Effective when one input is small or indexed lookups are inexpensive |
| Hash Join | Builds a hash structure for matching join keys |
| Merge Join | Uses ordered inputs to match corresponding keys |

PostgreSQL selects an execution strategy based on available statistics, indexes, estimated row counts, and query conditions.

The JavaScript, C++, and Java implementations use hash-based lookup structures to demonstrate efficient equality joins.

### 11.3 Query Plans

`EXPLAIN` displays the planned execution strategy.

`EXPLAIN ANALYZE` executes the query and reports actual execution information.

`BUFFERS` provides information about buffer activity.

The Python implementation demonstrates SQLite query-plan inspection.

Actual PostgreSQL performance should be evaluated using representative data volumes and realistic workloads.

### 11.4 Avoiding Unnecessary Row Multiplication

Joining multiple one-to-many relations before aggregation can produce duplicated combinations.

For example, joining employee records directly to multiple project assignments can inflate salary totals.

The PostgreSQL reporting query avoids this problem by calculating employee, project, and assignment metrics independently in CTEs before combining the aggregated results.

## 12. Security Considerations

The implementations demonstrate several database security principles.

- Use parameterized queries instead of concatenating untrusted values.
- Apply database constraints to reject invalid records.
- Limit database permissions according to operational responsibilities.
- Avoid exposing sensitive employee information unnecessarily.
- Use transactions for related updates.
- Apply appropriate access controls to reporting and audit tables.
- Validate values before passing them to database operations.

The Python implementation uses parameter binding with SQLite.

The PostgreSQL implementation includes an example read-only reporting role.

The JavaScript, C++, and Java implementations validate relational references and numeric values before performing analytical operations.

The in-memory implementations are educational query models. They do not provide the transaction isolation, access control, durability, or concurrency guarantees of a production relational database.

## 13. Implementation Architecture

### 13.1 Python

The Python script uses the standard-library `sqlite3` module.

Its `AdvancedSQLLab` class provides:

- Database initialization.
- Relational schema creation.
- Sample-data insertion.
- Index creation.
- View creation.
- SQL execution.
- Query result formatting.
- Transaction management.
- Automated assertions.

SQLite provides a convenient local SQL environment without requiring a separate database server.

The implementation uses recursive CTEs, standard joins, window functions, and views. FULL OUTER JOIN requires SQLite 3.39 or later.

The script uses an in-memory database by default.

### 13.2 JavaScript

The JavaScript implementation uses Node.js standard-library capabilities.

Its principal class is `RelationalDatabase`.

The class maintains relational records using arrays and Maps.

The implementation includes:

- Hash-based joins.
- Scalar and correlated subquery models.
- EXISTS-style and NOT EXISTS-style filtering.
- Intermediate CTE-like relations.
- Ranking and running aggregates.
- Reusable view functions.
- Asynchronous query execution.
- Event-driven query auditing.

The `EventEmitter` interface separates query execution from execution monitoring.

The `executeQuery` method reports successful operations and failures through events.

The implementation is an in-memory relational simulation rather than a complete SQL parser or database server.

### 13.3 C++17

The C++ implementation develops a relational analytics engine.

Its domain structures represent employees, departments, projects, assignments, and analytical result records.

The `Repository` class owns the relational data and validates its relationships.

The implementation uses:

- `unordered_map` for indexed joins and aggregate lookups.
- `unordered_set` for uniqueness and membership tests.
- `vector` for relational collections.
- `sort` for ordered window calculations.
- `accumulate` for aggregate calculations.
- `optional` for handling the initial window state.
- Exception handling for invalid input and broken relationships.

The window engine calculates ROW_NUMBER, RANK, DENSE_RANK, and running salary totals.

The department statistics implementation separates aggregation from filtering, reproducing the logical structure of a CTE.

### 13.4 Java 17

The Java implementation uses an enterprise-oriented service architecture.

Its major components are:

| Component | Responsibility |
|---|---|
| Domain records | Represent immutable business data |
| Repository interface | Abstract record retrieval |
| InMemoryRepository | Supply immutable record collections |
| DataStore | Validate relational relationships |
| QueryService | Execute analytical operations |
| QueryAudit | Record query execution measurements |

Java records provide compact immutable domain types.

The generic `hashJoin` method demonstrates reusable equality-join processing.

The `QueryService` separates analytical operations from storage.

The implementation also uses streams, collectors, immutable result lists, and custom exceptions.

The query audit captures elapsed execution time. Its in-memory execution model does not represent the full execution or transaction behavior of PostgreSQL.

### 13.5 PostgreSQL

The PostgreSQL script provides the authoritative relational implementation.

It contains:

- Schema and table definitions.
- Primary and foreign keys.
- Constraints and indexes.
- Sample records.
- Multiple JOIN types.
- Scalar, multi-row, correlated, EXISTS, and NOT EXISTS subqueries.
- Ordinary and recursive CTEs.
- Ranking and aggregate window functions.
- Standard views.
- Functions and a stored procedure.
- Triggers and audit records.
- Transactions and savepoints.
- Query plans and analytical reports.

The schema uses a dedicated namespace named `advanced_sql_lab` to separate the demonstration objects from unrelated database objects.

## 14. Comparison of Implementation Perspectives

| Capability | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Relational storage | SQLite | Arrays and Maps | STL containers | Repository collections | Tables |
| INNER JOIN | SQL | Hash join | Hash join | Generic hash join | Native SQL |
| LEFT JOIN | SQL | Hash join with unmatched rows | Indexed lookup | Optional department relation | Native SQL |
| Subqueries | Native SQL | Relational filtering | Predicate evaluation | Stream-based filtering | Native SQL |
| CTEs | Native SQL | Intermediate relations | Materialized aggregates | Analytical pipelines | Native SQL |
| Window functions | Native SQL | Manual calculation | Manual calculation | Manual calculation | Native SQL |
| Views | Database views | Reusable functions | Reusable projections | Service methods | Database views |
| Validation | Assertions and constraints | Explicit checks | Exceptions | Domain validation | Constraints and triggers |
| Transactions | SQLite transactions | Not implemented | Not implemented | Not implemented | Native transactions |

The implementations intentionally provide different engineering perspectives rather than identical translations of one program.

## 15. Execution Requirements

| Deliverable | Runtime | Dependencies |
|---|---|---|
| Python | Python 3.10+ | Standard library |
| JavaScript | Node.js 18+ | Node.js standard library |
| C++17 | C++17 compiler | Standard library |
| Java | Java 17 | JDK standard library |
| PostgreSQL | PostgreSQL 15+ | PostgreSQL server |

### Python

Save the first source file as `advanced_sql.py`.

Run it using:

`python advanced_sql.py`

The script creates an in-memory SQLite database, executes its analytical queries, and performs validation assertions.

### JavaScript

Save the second source file as `advanced_sql.js`.

Run it using:

`node advanced_sql.js`

The program executes its query operations asynchronously and reports execution events.

### C++17

Save the third source file as `advanced_sql.cpp`.

Compile it using:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic advanced_sql.cpp -o advanced_sql`

Run it using:

`./advanced_sql`

On Windows, execute `advanced_sql.exe`.

### Java 17

Save the fourth source file as `AdvancedSQL.java`.

Compile it using:

`javac AdvancedSQL.java`

Run it using:

`java AdvancedSQL`

### PostgreSQL

Save the fifth source file as `advanced_sql.sql`.

Execute it using:

`psql -d your_database -f advanced_sql.sql`

The database user must have sufficient permissions to create schemas, tables, functions, procedures, indexes, and triggers.

The script drops and recreates the `advanced_sql_lab` schema. Existing objects in that schema will be deleted.

## 16. Validation and Edge Cases

The implementations address several important database conditions.

| Condition | Expected behavior |
|---|---|
| Employee without department | Retained by LEFT JOIN |
| Department without employees | Retained by department reporting views |
| Employee without manager | Manager displayed as absent |
| Equal employee salaries | Ranking functions handle ties |
| Empty department | Aggregate values handled using NULL or zero |
| Missing employee identifier | Validation failure |
| Duplicate employee identifier | Uniqueness validation failure |
| Invalid project assignment | Referential validation failure |
| Negative salary | Rejected |
| Negative project hours | Rejected |
| Missing subquery match | EXISTS and NOT EXISTS return appropriate results |
| Invalid ranking limit | Rejected |
| Invalid salary update | Transactional operation fails |
| Recursive hierarchy | Traversal depth and cycle safeguards |

A production implementation must also consider concurrent modifications, database connection management, query timeouts, data retention, access controls, and workload-specific indexing.

## 17. Practical Analytical Applications

The demonstrated SQL mechanisms support several common organizational reporting requirements.

| Analytical requirement | SQL mechanism |
|---|---|
| Employee and department reporting | INNER JOIN and LEFT JOIN |
| Management hierarchy | SELF JOIN and recursive CTE |
| Employees above organizational salary average | Scalar subquery |
| Employees above departmental salary average | Correlated subquery |
| Departments containing employees | EXISTS |
| Departments without employees | NOT EXISTS |
| Department-level salary statistics | CTE and aggregate functions |
| Highest-paid employee in each department | ROW_NUMBER and RANK |
| Salary position with ties | RANK and DENSE_RANK |
| Cumulative departmental salary | SUM window function |
| Historical salary comparison | LAG |
| Employee and project utilization | Multi-table JOIN |
| Reusable departmental reporting | Views |
| Salary modification history | Trigger and audit table |

## 18. Technical Limitations

The implementations have different execution guarantees.

The PostgreSQL script executes genuine SQL operations and uses database-managed constraints, transactions, indexes, and query planning.

The Python implementation executes SQL through SQLite. PostgreSQL-specific features such as PL/pgSQL procedures, PostgreSQL triggers, and `FILTER` aggregation are not reproduced in Python.

The JavaScript, C++17, and Java 17 implementations simulate relational operations using in-memory structures. They demonstrate query-processing concepts but are not complete SQL execution engines.

Their in-memory collections do not provide database durability, transaction isolation, persistent indexing, or concurrent transaction management.

The recursive hierarchy examples limit traversal depth. A complete production hierarchy service should also enforce hierarchy integrity when relationships are inserted or modified.

The performance of an actual database query depends on data distribution, relation cardinality, indexes, statistics, available memory, execution plans, and concurrent workload.

These distinctions are important when evaluating whether an in-memory analytical model is appropriate for a production data-processing requirement.
