# SQL Fundamentals

## 1. Introduction

Structured Query Language (SQL) is used to define, retrieve, manipulate, and manage data stored in relational database management systems.

A relational database organizes information into tables. Each table contains rows and columns.

This project implements seven fundamental SQL operations:

| SQL operation | Purpose |
|---|---|
| SELECT | Retrieve records |
| INSERT | Add records |
| UPDATE | Modify existing records |
| DELETE | Remove records |
| WHERE | Filter records |
| ORDER BY | Sort records |
| GROUP BY | Aggregate records into groups |

The five implementations demonstrate these concepts using Python, JavaScript, C++17, Java 17, and PostgreSQL.

## 2. Database Domain

The implementations use an inventory management scenario.

An organization maintains product information, including product names, categories, prices, and stock quantities.

### Database entities

**Categories**

Stores the classification of products.

| Field | Description |
|---|---|
| category_id | Unique category identifier |
| category_name | Category name |
| description | Category description |
| created_at | Creation timestamp |

**Products**

Stores individual inventory records.

| Field | Description |
|---|---|
| product_id | Unique product identifier |
| product_name | Product name |
| category_id | Associated category |
| price | Product price |
| stock | Available inventory quantity |
| is_active | Product availability status |
| created_at | Record creation timestamp |
| updated_at | Last modification timestamp |

### Relationship

A category can contain multiple products. Each product belongs to one category.

Plain-text relational representation:

Categories (1) -------- (N) Products

The `category_id` column connects the two tables.

## 3. SELECT

`SELECT` retrieves information from one or more database tables.

General structure:

`SELECT column_name FROM table_name;`

Selecting specific columns reduces unnecessary data retrieval.

Example:

`SELECT product_name, price FROM products;`

Selecting every column:

`SELECT * FROM products;`

The PostgreSQL implementation also demonstrates `INNER JOIN` to retrieve product and category information together.

### JOIN distinction

- `INNER JOIN` returns matching records from both tables.
- `LEFT JOIN` retains every record from the left table, including records without a matching right-side record.

The category reporting query uses `LEFT JOIN` so categories without products can still appear in the report.

## 4. INSERT

`INSERT` adds new records to a table.

General structure:

`INSERT INTO products (product_name, price, stock) VALUES ('Laptop', 65000, 12);`

The column list specifies where values are stored.

Important considerations:

- Required columns must receive valid values.
- Primary keys must remain unique.
- Foreign keys must reference existing records.
- Data types must match the target columns.
- Check constraints must be satisfied.

The PostgreSQL implementation uses generated identity columns for primary keys.

Its sample products are inserted using a relational query that connects product categories with their identifiers.

Parameterized statements are used in the Python implementation to prevent SQL injection through user-supplied values.

## 5. UPDATE

`UPDATE` modifies existing records.

General structure:

`UPDATE products SET price = 70000 WHERE product_id = 1;`

The `SET` clause specifies the new values.

The `WHERE` clause identifies which records should change.

### Updating multiple records

`UPDATE products SET price = price * 1.10 WHERE category_id = 1;`

This applies a 10% price increase to products belonging to the selected category.

### Important distinction

An UPDATE statement without a WHERE condition modifies every row in the target table.

For this reason, production applications should validate the target records and use transactions when multiple dependent modifications are required.

PostgreSQL's `RETURNING` clause can display the modified records immediately.

## 6. DELETE

`DELETE` removes records from a table.

General structure:

`DELETE FROM products WHERE product_id = 1;`

A conditional deletion:

`DELETE FROM products WHERE stock = 0;`

The WHERE condition controls which records are removed.

### DELETE versus DROP

These operations have different purposes.

| Operation | Effect |
|---|---|
| DELETE | Removes selected table rows |
| TRUNCATE | Removes all rows efficiently |
| DROP TABLE | Removes the table structure and its data |

DELETE preserves the table definition.

The PostgreSQL script demonstrates rollback-safe deletion using transactions.

Foreign-key constraints also prevent deleting a category that is still referenced by products.

## 7. WHERE

`WHERE` restricts the records returned or affected by an SQL statement.

### Comparison operators

| Operator | Meaning |
|---|---|
| `=` | Equal to |
| `<>` | Not equal to |
| `>` | Greater than |
| `<` | Less than |
| `>=` | Greater than or equal to |
| `<=` | Less than or equal to |

### Logical operators

**AND**

Every specified condition must be true.

`SELECT * FROM products WHERE price >= 10000 AND stock >= 5;`

**OR**

At least one condition must be true.

`SELECT * FROM products WHERE category_id = 1 OR category_id = 2;`

**NOT**

Reverses a condition.

`SELECT * FROM products WHERE NOT is_active;`

### Additional filtering operators

**BETWEEN**

`SELECT * FROM products WHERE price BETWEEN 1000 AND 40000;`

BETWEEN includes both boundary values.

**IN**

`SELECT * FROM products WHERE category_id IN (1, 3);`

IN checks membership in a specified set.

**LIKE**

`SELECT * FROM products WHERE product_name LIKE 'Office%';`

LIKE performs pattern matching.

- `%` matches zero or more characters.
- `_` matches exactly one character.

PostgreSQL also supports `ILIKE` for case-insensitive pattern matching.

**IS NULL**

`SELECT * FROM products WHERE description IS NULL;`

NULL represents an unknown or missing value. It must be tested using `IS NULL` or `IS NOT NULL`, not ordinary equality comparison.

## 8. ORDER BY

`ORDER BY` arranges query results according to one or more columns.

### Ascending order

`SELECT * FROM products ORDER BY price ASC;`

ASC arranges values from lowest to highest.

### Descending order

`SELECT * FROM products ORDER BY price DESC;`

DESC arranges values from highest to lowest.

### Multiple-column sorting

`SELECT * FROM products ORDER BY price DESC, product_name ASC;`

The database sorts by price first. Product names determine the order when prices are equal.

### Pagination

PostgreSQL supports LIMIT and OFFSET.

`SELECT * FROM products ORDER BY product_id LIMIT 10 OFFSET 0;`

LIMIT restricts the number of returned rows.

OFFSET skips an initial number of rows.

For large datasets, keyset pagination using an indexed identifier is often more efficient and stable than large OFFSET values.

## 9. GROUP BY

`GROUP BY` combines records with matching values into groups.

It is commonly used with aggregate functions.

### Aggregate functions

| Function | Purpose |
|---|---|
| COUNT() | Counts records |
| SUM() | Calculates a total |
| AVG() | Calculates an average |
| MIN() | Finds the minimum |
| MAX() | Finds the maximum |

### Category aggregation

`SELECT category_id, COUNT(*) FROM products GROUP BY category_id;`

This produces one result per category.

### Multiple aggregates

The PostgreSQL implementation calculates:

- Number of products per category.
- Total inventory quantity.
- Average product price.
- Minimum product price.
- Maximum product price.
- Total inventory valuation.

Inventory valuation is calculated using:

`SUM(price * stock)`

### GROUP BY versus ORDER BY

These operations are not interchangeable.

| GROUP BY | ORDER BY |
|---|---|
| Combines records into groups | Sorts returned records |
| Commonly uses aggregate functions | Uses sorting expressions |
| Changes the granularity of results | Preserves individual result rows unless aggregation is already performed |

### HAVING

`HAVING` filters aggregated groups.

Example:

`SELECT category_id, COUNT(*) FROM products GROUP BY category_id HAVING COUNT(*) >= 2;`

The distinction is important:

- WHERE filters individual records before grouping.
- HAVING filters groups after aggregation.

## 10. SQL Execution Workflow

A typical SQL SELECT statement follows a logical processing sequence:

FROM  
→ WHERE  
→ GROUP BY  
→ HAVING  
→ SELECT  
→ ORDER BY  
→ LIMIT / OFFSET

This is a logical processing model, not necessarily the physical execution order chosen by the database optimizer.

Understanding this sequence helps explain why aggregate expressions generally cannot be used directly in WHERE conditions.

## 11. PostgreSQL Implementation

The PostgreSQL file provides the relational database implementation.

### Database features

| Feature | Implementation |
|---|---|
| Schema | `sql_fundamentals` |
| Primary keys | Generated identity columns |
| Foreign keys | Product-to-category relationship |
| Unique constraints | Category names |
| Check constraints | Non-negative prices and stock |
| Indexes | Category, price, stock, and composite filtering |
| View | Product inventory report |
| Function | Category statistics |
| Procedure | Validated stock update |
| Trigger | Automatic modification timestamp |
| CTE | Category summary |
| Transaction | Commit and rollback |
| EXPLAIN | Query execution inspection |

### Integrity constraints

Database constraints protect data independently of the application.

The implementation enforces:

- Unique category names.
- Non-empty product names.
- Non-negative product prices.
- Non-negative stock quantities.
- Valid category references.

These constraints prevent invalid records from entering the database through different application interfaces.

### Indexing

Indexes can improve query performance when frequently used filtering and sorting columns are indexed.

The implementation includes:

- `idx_products_category`
- `idx_products_price`
- `idx_products_stock`
- `idx_products_active_price`
- `idx_products_category_price`

Indexes require additional storage and increase the cost of INSERT, UPDATE, and DELETE operations.

They should be selected according to actual query patterns rather than added indiscriminately.

## 12. Python Implementation

The Python script uses SQLite through the standard-library `sqlite3` module.

### Implemented mechanisms

- `Product` dataclass for product records.
- `ProductDatabase` class for database operations.
- Parameterized SQL statements.
- Exception handling.
- Context-managed transactions.
- Query execution plan inspection.
- Input validation.
- Referential integrity enforcement.

SQLite provides a lightweight relational database for demonstrating SQL operations without requiring a separate database server.

The connection uses an in-memory database by default.

Changing the database argument to a file path allows the data to persist between program executions.

## 13. JavaScript Implementation

The JavaScript file uses Node.js standard-library capabilities to model relational operations through in-memory data structures.

### Implemented mechanisms

| Mechanism | Purpose |
|---|---|
| Map | Product record storage |
| Set | Category management |
| EventEmitter | Database event notifications |
| Structured cloning | Transaction snapshots |
| Promises | Asynchronous transaction demonstration |
| Private class fields | Encapsulated application state |
| Validation errors | Invalid input handling |

The implementation models the behavior of fundamental SQL operations rather than executing SQL against an external database.

Its event-driven structure provides a distinct application-level perspective.

The transaction model is illustrative. It does not provide the concurrency isolation, durability, or crash recovery of a relational database.

## 14. C++17 Implementation

The C++ program models an inventory query engine using standard library containers.

### Data structures

| Structure | Purpose |
|---|---|
| `map` | Product storage indexed by identifier |
| `set` | Unique category collection |
| `vector` | Query result collections |
| `optional` | Optional filtering conditions |
| `struct` | Product and aggregate records |
| `enum class` | Category classification |

### Transaction handling

The transaction method creates a temporary copy of the database.

Changes are applied to the copy.

If every operation succeeds, the temporary state replaces the original state.

If an exception occurs, the original state remains unchanged.

This demonstrates a strong exception guarantee for the in-memory model.

It does not replace a database transaction with durable storage or concurrent transaction management.

## 15. Java 17 Implementation

The Java implementation uses an enterprise-oriented repository model.

### Domain design

- `Product` is an immutable record.
- `ProductFilter` encapsulates filtering conditions.
- `CategoryReport` represents aggregated information.
- `ProductRepository` manages product operations.
- Custom exceptions distinguish validation failures from missing records.

Java Streams provide filtering, sorting, and grouping capabilities.

`BigDecimal` is used for monetary values to avoid the precision problems associated with binary floating-point arithmetic.

The repository uses synchronized methods to protect its in-memory state from concurrent access within the same application instance.

Its copy-on-write transaction demonstrates atomic state replacement for the example. It is not a substitute for database isolation or durable transaction processing.

## 16. Performance Considerations

The complexity of operations depends on the underlying implementation.

| Operation | Typical complexity |
|---|---|
| SELECT all | O(n) |
| WHERE without index | O(n) |
| ORDER BY | O(n log n) |
| GROUP BY with hash aggregation | Expected O(n) |
| GROUP BY with ordered structures | O(n log n) |
| INSERT with indexed storage | Depends on index structure |
| UPDATE | Depends on lookup and index maintenance |
| DELETE | Depends on lookup and index maintenance |

Here, n represents the number of records.

Database optimizers may select different execution strategies depending on table size, indexes, data distribution, and query conditions.

For production workloads:

- Retrieve only required columns.
- Use parameterized statements.
- Create indexes for frequently queried conditions.
- Avoid unnecessary sorting.
- Use LIMIT for bounded result sets.
- Examine query plans.
- Use connection pooling in server applications.
- Avoid unnecessary repeated queries.
- Monitor index usage and database statistics.

## 17. Security Considerations

SQL security is essential when applications process externally supplied input.

### SQL injection

Unsafe query construction:

`SELECT * FROM products WHERE product_name = '` followed by untrusted input.

An attacker could manipulate the SQL statement.

The safer approach is to use parameterized queries.

Python example:

`cursor.execute("SELECT * FROM products WHERE product_id = ?", (product_id,))`

PostgreSQL applications should use the parameter-binding mechanism provided by their database driver.

### Additional controls

- Apply least-privilege database permissions.
- Validate input types and ranges.
- Use prepared statements.
- Protect database credentials.
- Restrict access to sensitive records.
- Audit important modifications.
- Use transactions for dependent operations.
- Avoid exposing database error details to external users.

## 18. Edge Cases and Failure Handling

The implementations demonstrate several important failure conditions.

| Condition | Expected behavior |
|---|---|
| Negative price | Reject the record |
| Negative stock | Reject the record |
| Empty product name | Reject the record |
| Unknown category | Reject the record |
| Missing product identifier | Report an error |
| Invalid price range | Reject the filter |
| Empty query result | Return an empty collection |
| Failed transaction | Restore previous state |
| Duplicate category | Reject duplicate insertion |
| Zero-stock product | Identify through filtering |

An empty SELECT result is not a database failure. It is a valid query result.

An UPDATE or DELETE operation affecting zero rows should be checked when the application expects a particular record to exist.

## 19. Practical SQL Workflow

The inventory application follows this sequence:

Database schema  
→ Category creation  
→ Product insertion  
→ Product retrieval  
→ Conditional filtering  
→ Result sorting  
→ Category aggregation  
→ Product modification  
→ Product deletion  
→ Transaction validation  
→ Reporting

Each operation has a separate responsibility.

SELECT retrieves information.

INSERT introduces new records.

UPDATE modifies existing information.

DELETE removes records.

WHERE determines which records qualify.

ORDER BY determines result ordering.

GROUP BY produces aggregated results.

Together, these operations form the foundation of relational database application development.

## 20. Implementation Comparison

| Language | Main implementation perspective | Storage |
|---|---|---|
| Python | SQL execution and database interaction | SQLite |
| JavaScript | Event-driven query and state management | In-memory Map |
| C++17 | STL-based query and transaction engine | In-memory containers |
| Java 17 | Enterprise repository and immutable domain model | In-memory collections |
| PostgreSQL | Relational schema, queries, constraints, and procedures | PostgreSQL database |

The implementations deliberately distinguish actual SQL execution from application-level simulation.

Python and PostgreSQL execute SQL statements.

JavaScript, C++17, and Java 17 model the corresponding data operations using their respective language features.

This distinction is important when evaluating database persistence, query optimization, transaction guarantees, concurrency, and data integrity.
