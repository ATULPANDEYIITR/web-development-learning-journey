# PostgreSQL Fundamentals

## 1. Introduction

PostgreSQL is an open-source relational database management system (RDBMS). It stores structured information in tables and provides mechanisms for defining relationships, enforcing data integrity, retrieving records, and managing concurrent database operations.

A relational database organizes information into relations represented by tables. Each table has a defined structure consisting of columns, while individual records are represented by rows.

This project implements a university database to demonstrate fundamental relational database concepts through five independent implementations:

- Python: Object-oriented relational database simulation with optional PostgreSQL connectivity.
- JavaScript: Event-driven database model with asynchronous PostgreSQL integration.
- C++17: Relational data management using STL containers, indexed lookups, and transaction snapshots.
- Java 17: Enterprise-oriented relational model using records, interfaces, collections, and transaction management.
- PostgreSQL: Executable relational schema with constraints, queries, joins, indexes, views, functions, procedures, triggers, and transactions.

## 2. Relational Database Architecture

The university database contains four principal tables:

| Table | Purpose | Primary key |
|---|---|---|
| departments | Stores academic departments | department_id |
| students | Stores student information | student_id |
| courses | Stores course information | course_id |
| enrollments | Connects students and courses | enrollment_id |

The relationship structure is:

    departments
         |
         | 1
         |
         | N
       students
         |
         | 1
         |
         | N
      enrollments
         |
         | N
         |
         | 1
       courses

The relationships represent:

- One department can contain multiple students.
- Each student belongs to one department.
- One student can enroll in multiple courses.
- One course can contain multiple students.
- Enrollments connect students and courses.

The enrollment table implements a many-to-many relationship through two foreign keys.

## 3. Databases, Schemas, and Tables

### Database

A database is an organized collection of related information managed by a database management system.

PostgreSQL supports multiple databases within a server instance. Each database can contain schemas and database objects.

### Schema

A schema provides a logical namespace for database objects.

The SQL implementation creates a schema named `university`.

Its tables are referenced using qualified names such as `university.students`.

Schemas support organization, access management, and separation of application objects.

### Tables

A table represents a relation containing rows and columns.

The `students` table stores student records, while the `departments` table stores department records.

Each table has a defined structure and integrity rules.

### Rows

A row represents one record.

For example, a student row contains:

| student_id | student_name | email | department_id |
|---:|---|---|---:|
| 1 | Aarav Sharma | aarav@example.com | 1 |

The row represents one student and associates that student with a department.

### Columns

A column represents an individual attribute.

The student table contains:

- `student_id`
- `student_name`
- `email`
- `department_id`
- `enrollment_date`
- `created_at`

Every column has a defined data type and may have additional constraints.

## 4. PostgreSQL Data Types

PostgreSQL provides different data types according to the nature of stored information.

| Data type | Purpose | Project usage |
|---|---|---|
| BIGINT | Large integer values | Primary and foreign keys |
| INTEGER | Standard integer values | Course credits |
| VARCHAR(n) | Variable-length text | Names and emails |
| NUMERIC(5,2) | Exact decimal values | Student grades |
| DATE | Calendar date | Enrollment date |
| TIMESTAMPTZ | Timestamp with time zone | Creation timestamps |
| BOOLEAN | True or false | Application state |
| JSONB | Binary JSON representation | Audit records |

Selecting suitable data types improves storage efficiency and prevents invalid representations.

For example, `NUMERIC(5,2)` is appropriate for grades requiring decimal precision. Floating-point types are generally unsuitable for exact financial or decimal calculations.

## 5. Primary Keys

A primary key uniquely identifies each row in a table.

The project defines:

- `departments.department_id`
- `students.student_id`
- `courses.course_id`
- `enrollments.enrollment_id`

A primary key provides two essential properties:

1. Uniqueness: two rows cannot have the same primary key.
2. Non-nullability: every row must have a primary key value.

PostgreSQL supports several primary key strategies, including identity columns, sequences, and manually assigned identifiers.

The implementation uses:

`GENERATED ALWAYS AS IDENTITY`

PostgreSQL generates the identifier automatically when a record is inserted.

A primary key is a logical identification mechanism. Its value does not necessarily represent a meaningful business attribute.

## 6. Foreign Keys

A foreign key establishes a relationship between two tables.

For example:

`students.department_id` references `departments.department_id`.

This establishes a relationship between students and departments.

The foreign key prevents a student from referencing a department that does not exist.

The enrollment table contains two foreign keys:

- `student_id` references `students.student_id`.
- `course_id` references `courses.course_id`.

Consequently, an enrollment cannot reference a nonexistent student or course.

### Referential actions

PostgreSQL supports several actions when a referenced record is updated or deleted.

| Action | Behaviour |
|---|---|
| RESTRICT | Prevents an operation that would violate the relationship |
| CASCADE | Propagates an update or deletion |
| SET NULL | Sets the referencing value to NULL |
| SET DEFAULT | Assigns the column's default value |
| NO ACTION | Checks the constraint according to its enforcement timing |

The project uses `ON DELETE RESTRICT` for student and department relationships.

This prevents accidental removal of records that are still referenced.

## 7. Relationships Between Tables

### One-to-one

A one-to-one relationship associates one record in a table with at most one record in another table.

It can be implemented through a foreign key combined with a unique constraint.

### One-to-many

A one-to-many relationship allows one parent record to have multiple child records.

The project demonstrates this relationship through departments and students.

One department can have multiple students, but each student references one department.

### Many-to-many

A many-to-many relationship allows multiple records in one table to associate with multiple records in another table.

The project implements this through students, courses, and enrollments.

The enrollment table acts as an associative table.

Its composite unique constraint:

`UNIQUE (student_id, course_id)`

prevents the same student from enrolling in the same course twice.

The independent `enrollment_id` primary key identifies each enrollment record.

## 8. Database Constraints

Constraints enforce data integrity at the database level.

| Constraint | Function | Project example |
|---|---|---|
| PRIMARY KEY | Unique row identification | student_id |
| FOREIGN KEY | Referential integrity | department_id |
| UNIQUE | Prevents duplicate values | email |
| NOT NULL | Requires a value | student_name |
| CHECK | Validates a condition | credits BETWEEN 1 AND 10 |

### Unique constraints

The student email column has a unique constraint.

This prevents two student records from using the same email address.

### Check constraints

The course credits column must contain a value between 1 and 10.

The grade column must contain a value between 0 and 100 when a grade is supplied.

SQL uses three-valued logic involving TRUE, FALSE, and UNKNOWN. Consequently, a CHECK constraint alone does not necessarily prohibit NULL values. The grade column permits NULL to represent an enrollment without an assigned grade.

### NOT NULL

The `NOT NULL` constraint requires a value.

It is different from `CHECK`, because a CHECK expression that evaluates to UNKNOWN does not fail the constraint.

## 9. CRUD Operations

CRUD represents the four basic operations performed on database records.

| Operation | SQL statement | Purpose |
|---|---|---|
| Create | INSERT | Adds records |
| Read | SELECT | Retrieves records |
| Update | UPDATE | Changes existing records |
| Delete | DELETE | Removes records |

### INSERT

The SQL implementation inserts departments, students, courses, and enrollments.

`INSERT INTO` specifies the target table and columns.

`ON CONFLICT DO NOTHING` makes sample-data insertion repeatable when the corresponding unique value already exists.

### SELECT

`SELECT` retrieves records.

The project demonstrates retrieving:

- All columns using `SELECT *`.
- Selected columns.
- Records satisfying conditions.
- Related records through joins.
- Aggregated information.

### UPDATE

`UPDATE` modifies existing records.

The enrollment example updates a student's grade.

A WHERE condition identifies the intended record. Without an appropriate WHERE condition, an UPDATE can modify every row in a table.

### DELETE

`DELETE` removes records.

Foreign key restrictions can prevent deleting records referenced by other tables.

The Python, JavaScript, C++17, and Java 17 implementations explicitly simulate this behaviour through validation.

## 10. SQL Joins

A join combines related information from multiple tables.

### INNER JOIN

An INNER JOIN returns rows for which the join condition matches.

The project joins students with departments using:

`students.department_id = departments.department_id`

It also performs a three-table join across students, courses, and enrollments.

### LEFT JOIN

A LEFT JOIN returns all records from the left table and matching records from the right table.

When no matching right-side record exists, the right-side columns contain NULL.

The department report uses LEFT JOIN so departments without students remain visible.

### Join comparison

| Join | Result |
|---|---|
| INNER JOIN | Matching records from both sides |
| LEFT JOIN | All left records and matching right records |
| RIGHT JOIN | All right records and matching left records |
| FULL OUTER JOIN | Matching and unmatched records from both sides |
| CROSS JOIN | Cartesian product of both relations |

Join selection affects the meaning of a query, particularly when unmatched records are important.

## 11. Filtering and Subqueries

The project demonstrates filtering through WHERE conditions.

Examples include:

- Retrieving students belonging to a department.
- Finding grades greater than or equal to a threshold.
- Finding students enrolled in courses with specified performance.
- Identifying students without enrollments.

A subquery is a query nested within another SQL statement.

The student-performance example uses a subquery to identify students with grades of at least 90.

Subqueries can be used with IN, EXISTS, comparison operators, and other SQL expressions.

## 12. Aggregation and GROUP BY

Aggregate functions calculate values across multiple records.

| Function | Purpose |
|---|---|
| COUNT | Counts records |
| SUM | Calculates a total |
| AVG | Calculates an average |
| MIN | Finds the minimum |
| MAX | Finds the maximum |

The department report uses COUNT to determine the number of students in each department.

The course report calculates enrollment counts and grade statistics.

`GROUP BY` divides records into groups before aggregate calculations.

`HAVING` filters the resulting groups.

The distinction is important:

- WHERE filters individual rows before grouping.
- HAVING filters groups after aggregation.

## 13. Common Table Expressions

A Common Table Expression (CTE) defines a named temporary result set within a SQL statement.

The project uses a CTE named `student_performance`.

It calculates:

- Student identifiers.
- Student names.
- Number of enrolled courses.
- Average grades.

CTEs improve query organization and make complex reporting statements easier to understand.

They can also support recursive queries for hierarchical data.

## 14. Indexes

An index is a database structure that helps PostgreSQL locate records without scanning every row.

The SQL implementation creates indexes for:

- Student department references.
- Enrollment student references.
- Enrollment course references.
- Non-null grades.
- Student creation timestamps.

Primary keys and unique constraints automatically create supporting unique indexes.

PostgreSQL does not automatically create indexes on referencing foreign key columns. Such indexes are often useful for joins and for checking whether referenced records can be updated or deleted.

### Index trade-offs

| Advantage | Cost |
|---|---|
| Faster indexed retrieval | Additional storage |
| Faster selective filtering | Slower inserts in some workloads |
| Improved join performance | Additional update and maintenance work |
| Efficient ordering in suitable queries | Index maintenance overhead |

An index is not automatically beneficial for every column.

Its value depends on query frequency, selectivity, table size, and write activity.

The SQL script uses `EXPLAIN ANALYZE` to inspect actual query execution.

## 15. Views

A view is a stored SQL query definition that behaves like a virtual table.

The project creates `student_enrollment_view`.

It combines:

- Student information.
- Department information.
- Course information.
- Enrollment information.
- Grades.

Views improve query reuse and can simplify reporting.

A normal PostgreSQL view does not independently store the result rows. A materialized view stores query results and requires refresh operations to reflect subsequent changes.

## 16. Functions and Procedures

PostgreSQL supports server-side functions and procedures.

### Functions

A function returns a value or a set of values.

The project implements `get_department_student_count`.

It receives a department identifier and returns the number of students in that department.

Functions can be incorporated into SQL queries.

### Procedures

A procedure performs an operation and is invoked through CALL.

The project implements `register_student`.

It validates student names, email addresses, and department references before inserting a record.

Functions and procedures are useful for encapsulating reusable database operations.

They have different invocation and return semantics.

## 17. Triggers and Auditing

A trigger automatically executes a database function when a specified database event occurs.

The project creates a student audit table and an associated trigger.

The trigger records:

- INSERT operations.
- UPDATE operations.
- DELETE operations.
- Previous row values.
- New row values.
- Operation timestamps.

The audit data uses JSONB to preserve the row representation.

A trigger executes within the transaction that caused it. If the transaction rolls back, its associated audit insert also rolls back.

Production audit systems require appropriate access restrictions, retention rules, and controls against unauthorized modification.

## 18. Transactions and ACID

A transaction groups database operations into one logical unit.

The PostgreSQL implementation demonstrates:

- BEGIN
- COMMIT
- SAVEPOINT
- ROLLBACK TO SAVEPOINT

Transactions follow the ACID properties.

| Property | Meaning |
|---|---|
| Atomicity | All operations succeed or the transaction is rolled back |
| Consistency | Database constraints and integrity rules remain satisfied |
| Isolation | Concurrent transactions are controlled according to the isolation level |
| Durability | Committed changes persist according to PostgreSQL durability configuration |

### Transaction workflow

    BEGIN
       |
       v
    Execute SQL statements
       |
       v
    Validate constraints
       |
       v
    All operations successful?
       |
       +---- Yes ----> COMMIT
       |
       +---- No -----> ROLLBACK

The Python, JavaScript, C++17, and Java 17 examples simulate transaction snapshots in memory.

These implementations demonstrate state restoration, but they do not reproduce PostgreSQL's actual transaction engine.

PostgreSQL uses mechanisms including Write-Ahead Logging (WAL), Multi-Version Concurrency Control (MVCC), locking, and transaction visibility rules.

## 19. Implementation Architecture

### Python

The Python implementation uses dataclasses to model database records.

Its `UniversityDatabase` class provides insertion, updating, deletion, joins, and integrity verification.

Dictionaries provide direct record lookup, while sets support uniqueness checks.

The `Transaction` context manager captures a database snapshot and restores it when an operation fails.

The optional PostgreSQL integration uses Psycopg 3 and parameterized SQL statements.

### JavaScript

The JavaScript implementation uses Maps for record storage and Sets for integrity validation.

EventEmitter provides event-driven notifications when students, courses, and enrollments are created.

Its transaction method supports asynchronous operations and restores the captured state after failures.

The optional PostgreSQL integration uses the Node.js `pg` package and connection pooling.

### C++17

The C++ implementation uses:

- `std::map` for record storage.
- `std::set` for enrollment uniqueness.
- `std::pair` for composite enrollment keys.
- Structs for relational records.
- Classes for database operations.
- Templates for transaction execution.

The implementation emphasizes explicit domain validation and deterministic state management.

### Java 17

The Java implementation uses records for immutable domain objects.

Its `StudentRepository` interface defines student operations.

The database service uses collections for record management and Streams for reporting.

The transaction manager captures a state snapshot and restores it when an operation fails.

The design separates record definitions, persistence simulation, repository operations, and transaction management.

### PostgreSQL

The SQL implementation is the actual relational database definition.

It provides persistent relational tables, database-managed identifiers, constraints, indexes, server-side operations, and transactional execution.

The four application-language implementations are educational in-memory simulations. Their transaction and concurrency characteristics are not equivalent to PostgreSQL.

## 20. Primary Keys and Foreign Keys: Technical Distinction

Primary keys and foreign keys serve different purposes.

| Characteristic | Primary key | Foreign key |
|---|---|---|
| Main purpose | Identifies a record | Establishes a relationship |
| Uniqueness | Required | Not inherently required |
| NULL values | Not permitted | Permitted unless NOT NULL is specified |
| Number per table | One primary key constraint | Multiple foreign key constraints |
| References | Defines row identity | References a candidate key in another table |

For example:

`students.student_id` identifies a student.

`students.department_id` references the department to which the student belongs.

A foreign key is not required to have the same name as its referenced primary key, but compatible data types are necessary.

## 21. Database Integrity

Database integrity ensures that stored information remains valid and consistent.

The project demonstrates several integrity mechanisms.

### Entity integrity

Every record has a unique primary key.

### Referential integrity

Foreign keys ensure that related records exist.

### Domain integrity

Data types and CHECK constraints restrict invalid values.

### Uniqueness integrity

Unique constraints prevent duplicate department names, student emails, course names, and student-course enrollment combinations.

These controls are enforced by PostgreSQL rather than relying exclusively on application validation.

Application validation remains useful because it can provide earlier and clearer error messages.

## 22. Error Handling and Failure Conditions

The implementations demonstrate several failure conditions:

| Failure | Expected behaviour |
|---|---|
| Duplicate email | Unique constraint violation |
| Invalid department identifier | Foreign key violation |
| Invalid course credits | Check constraint violation |
| Invalid grade | Check constraint violation |
| Duplicate enrollment | Composite unique constraint violation |
| Deleting referenced student | Referential integrity restriction |
| Failed transaction | Rollback or state restoration |
| Missing record | Record-not-found error |

The in-memory implementations validate these conditions before modifying records.

The PostgreSQL implementation delegates enforcement to database constraints and transaction processing.

## 23. Security and Production Considerations

Relational database security requires controls at both application and database levels.

Important practices include:

- Use parameterized SQL rather than constructing queries through string concatenation.
- Store connection credentials outside source files.
- Use dedicated database roles.
- Grant only required privileges.
- Restrict database network access.
- Enable TLS for connections where required.
- Protect sensitive personal information.
- Maintain backups and test restoration.
- Monitor query performance.
- Review audit records and database access.
- Use connection pooling for concurrent applications.
- Establish suitable transaction isolation levels.

The Python and JavaScript PostgreSQL examples use parameterized queries.

The Python implementation reads `DATABASE_URL` from an environment variable. The JavaScript implementation uses a PostgreSQL connection pool.

The PostgreSQL schema uses constraints as an independent integrity layer.

The sample credentials and student information are illustrative rather than production records.

## 24. Performance and Complexity

The in-memory implementations use different data structures.

| Operation | Typical implementation complexity |
|---|---|
| Dictionary or hash-map lookup | Average O(1) |
| Ordered map lookup | O(log n) |
| Set membership | Average O(1) |
| Linear search | O(n) |
| Sorting records | O(n log n) |
| Nested-loop join | O(n × m) |
| Indexed database lookup | Depends on index and query plan |

These are data-structure-level expectations, not guaranteed database execution times.

PostgreSQL chooses execution plans using statistics, available indexes, estimated cardinalities, and query costs.

For large datasets, performance analysis should consider:

- Query execution plans.
- Index selectivity.
- Join algorithms.
- Table statistics.
- Disk I/O.
- Memory consumption.
- Concurrent transactions.
- Connection management.

`EXPLAIN ANALYZE` provides actual execution information and is included in the SQL implementation.

## 25. Limitations of the Demonstration

The project deliberately uses a small university database to make relational concepts observable.

The application-language implementations do not provide a complete database engine.

Their limitations include:

- No persistent storage in the in-memory implementations.
- No real multi-user concurrency control.
- No MVCC implementation.
- No write-ahead logging.
- No distributed transaction support.
- Snapshot-based transactions can consume significant memory.
- In-memory indexing requires explicit maintenance.
- Simulated joins do not provide PostgreSQL query optimization.

The PostgreSQL implementation supplies the actual database functionality.

Its sample SQL is designed for a standalone learning schema. Production deployments require environment-specific permissions, migration management, backup policies, monitoring, and operational controls.

## 26. Executing the Implementations

### Python

Requirements:

- Python 3.10 or newer.
- Optional PostgreSQL connection through Psycopg 3.

The script runs its in-memory demonstrations without a database connection.

### JavaScript

Requirements:

- Node.js 18 or newer.
- Optional `pg` package for PostgreSQL connectivity.

The event-driven demonstration runs without external packages.

### C++17

Compile with a C++17-compatible compiler.

The implementation uses only the standard library.

### Java 17

Compile the source as `PostgreSQLFundamentals.java` and execute the `PostgreSQLFundamentals` class.

The implementation uses Java 17 standard-library capabilities.

### PostgreSQL

Execute the SQL script against a PostgreSQL database with permission to create schemas, tables, indexes, functions, procedures, and triggers.

The script uses the `university` schema and creates sample records for the demonstrations.

## 27. Conceptual Workflow

The complete relational workflow can be represented as:

    Database
       |
       v
    Schema
       |
       v
    Tables
       |
       +----------------------+
       |                      |
       v                      v
    Departments             Courses
       |
       v
    Students
       |
       v
    Enrollments
       |
       v
    Primary and Foreign Keys
       |
       v
    Constraints and Integrity
       |
       v
    INSERT / SELECT / UPDATE / DELETE
       |
       v
    JOIN / GROUP BY / Aggregation
       |
       v
    Indexes / Views / Functions
       |
       v
    Transactions and Auditing

This architecture demonstrates how relational structures, keys, constraints, and SQL operations work together to maintain consistent and meaningful database information.
