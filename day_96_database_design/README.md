# Database Design: Normalization, Relationships, Constraints, Indexes and Transactions

## 1. Database Design Fundamentals

Database design defines how information is represented, connected, validated, stored and retrieved.

A relational database organizes information into tables. Each table represents an entity or relationship. Rows represent individual records, and columns represent attributes.

The implementation uses an order management system involving customers, products, categories, orders and order items.

The principal design objective is to maintain data accuracy while supporting efficient queries and reliable transactions.

### Core relational terminology

| Term | Meaning |
|---|---|
| Database | Organized collection of related information |
| Schema | Logical namespace containing database objects |
| Table | Structured collection of records |
| Row | Individual record |
| Column | Attribute of a record |
| Primary key | Attribute or combination identifying a row |
| Foreign key | Reference to a key in another table |
| Candidate key | Attribute combination capable of uniquely identifying a row |
| Composite key | Key consisting of multiple attributes |
| Constraint | Rule restricting permitted database values |
| Index | Data structure supporting efficient retrieval |
| Transaction | Group of database operations treated as one logical unit |
| View | Stored query definition presented as a virtual table |
| Normalization | Process of organizing data to reduce redundancy and anomalies |

## 2. Relational Domain Model

The order management system contains five principal tables.

- Customers
- Categories
- Products
- Orders
- Order Items

Their relationships are represented as follows:

    CUSTOMERS
        |
        | One customer can place multiple orders
        |
        v
      ORDERS
        |
        | One order contains multiple order items
        |
        v
    ORDER_ITEMS
        |
        | Each item references one product
        |
        v
     PRODUCTS
        |
        | Each product belongs to one category
        |
        v
    CATEGORIES

An order and a product have a many-to-many relationship. The `order_items` table resolves this relationship into two one-to-many relationships.

The resulting design avoids storing multiple product identifiers inside one order record.

### Relationship cardinality

| Relationship | Cardinality | Implementation |
|---|---|---|
| Customer to Order | One-to-many | `orders.customer_id` |
| Category to Product | One-to-many | `products.category_id` |
| Order to Order Item | One-to-many | `order_items.order_id` |
| Product to Order Item | One-to-many | `order_items.product_id` |
| Order to Product | Many-to-many | `order_items` junction table |

## 3. Database Normalization

Normalization organizes relational data to reduce unnecessary duplication and prevent inconsistent updates.

### First Normal Form

First Normal Form requires:

- Each column contains a single value.
- Records have a consistent structure.
- Repeating groups are eliminated.
- Each row can be uniquely identified.

An unsuitable design might store multiple products in one order column.

    order_id | customer | products
    101      | Atul     | Laptop, Mouse, Keyboard

This structure creates difficulties when searching, updating or validating individual products.

The normalized implementation stores each product separately in `order_items`.

    order_id | product_id | quantity
    101      | 1          | 1
    101      | 2          | 2
    101      | 3          | 1

### Second Normal Form

Second Normal Form requires:

1. The table must satisfy First Normal Form.
2. Every non-key attribute must depend on the entire candidate key.

The `order_items` table uses a composite primary key:

`(order_id, product_id)`

Its quantity and purchase price depend on the complete order-product combination.

Customer names do not belong in this table because they depend on the order's customer relationship rather than the complete composite key.

### Third Normal Form

Third Normal Form requires:

1. The table must satisfy Second Normal Form.
2. Non-key attributes must not depend transitively on candidate keys.

Consider a poorly designed product table:

    product_id
    product_name
    category_id
    category_name

The category name depends on the category identifier rather than directly on the product identifier.

The corrected design separates categories and products.

    CATEGORIES
    category_id
    category_name

    PRODUCTS
    product_id
    category_id
    product_name
    unit_price

The category identifier connects the tables through a foreign key.

This reduces duplicated category information and prevents inconsistent category names.

### Normalization trade-offs

| Design consideration | Normalization benefit | Trade-off |
|---|---|---|
| Data duplication | Reduced redundancy | More joins |
| Updates | Fewer inconsistent changes | Multiple related records may require coordinated updates |
| Storage | Avoids repeated descriptive information | Additional relationship tables |
| Integrity | Clear dependency rules | More complex relational queries |
| Reporting | Consistent source records | Aggregation may require additional processing |

The order item purchase price is deliberately stored separately from the current product price.

This is an intentional historical snapshot. If the product price changes later, existing order totals must remain unchanged.

Normalization does not prohibit storing historical facts that are meaningful to a transaction.

## 4. Keys and Relationships

Keys identify records and establish relationships.

### Primary keys

Each principal entity uses an identifier.

Examples:

- `customers.customer_id`
- `categories.category_id`
- `products.product_id`
- `orders.order_id`

PostgreSQL uses identity columns to generate identifiers.

### Foreign keys

Foreign keys prevent references to nonexistent parent records.

For example:

`products.category_id` references `categories.category_id`.

A product cannot reference a category that does not exist.

### Composite primary keys

The `order_items` table uses:

`PRIMARY KEY (order_id, product_id)`

This prevents the same product from appearing more than once in the same order.

### Referential actions

The database defines behavior when referenced records are updated or deleted.

| Action | Behavior |
|---|---|
| RESTRICT | Prevents deletion when dependent records exist |
| CASCADE | Propagates applicable parent changes or deletions |
| SET NULL | Replaces a foreign key with NULL |
| SET DEFAULT | Replaces a foreign key with its default value |

The implementation uses:

- `ON DELETE RESTRICT` for customers and categories.
- `ON DELETE CASCADE` for order items when an order is deleted.
- `ON DELETE RESTRICT` for products referenced by order items.

These decisions preserve important historical relationships.

## 5. Database Constraints

Constraints enforce data integrity at the database level.

Application validation is useful, but it cannot replace database constraints because multiple applications or database sessions may modify the same information.

### Primary key constraint

Guarantees unique, non-null record identifiers.

### Foreign key constraint

Ensures that referenced parent records exist.

### UNIQUE constraint

Prevents duplicate values.

The customer email field uses a unique constraint.

The category-product combination also uses a unique constraint to prevent duplicate product names within the same category.

### NOT NULL constraint

Requires a value for essential attributes.

For example:

- Customer name
- Customer email
- Product category
- Order customer
- Order quantity

### CHECK constraint

Restricts permissible values.

Examples:

- Product price cannot be negative.
- Inventory cannot be negative.
- Order quantity must be positive.
- Order status must belong to an accepted set.

### Constraint enforcement layers

| Layer | Responsibility |
|---|---|
| Application validation | Reject invalid input before database operations |
| Database constraints | Enforce persistent data integrity |
| Foreign keys | Enforce relationships |
| Triggers | Implement additional database-side rules |
| Transactions | Prevent partially completed operations |

The Python, C++ and Java implementations demonstrate application-level enforcement. The PostgreSQL implementation also uses database constraints and triggers.

## 6. Database Indexes

An index improves retrieval by providing an alternative access structure to a table's rows.

Without an appropriate index, PostgreSQL may need to scan a large portion of a table.

The PostgreSQL implementation creates indexes for common query patterns.

| Index | Columns | Purpose |
|---|---|---|
| `idx_products_category` | `category_id` | Retrieve products by category |
| `idx_products_price` | `unit_price` | Support price filtering |
| `idx_orders_customer_date` | `customer_id, order_date DESC` | Retrieve customer order history |
| `idx_orders_status_date` | `status, order_date DESC` | Retrieve orders by status |
| `idx_order_items_product` | `product_id` | Find orders containing a product |
| `idx_audit_order_date` | `order_id, changed_at DESC` | Retrieve order audit history |

### Composite indexes

A composite index contains multiple columns.

For example:

`(customer_id, order_date DESC)`

It supports queries filtering by customer and sorting by order date.

Column order matters. An index beginning with `customer_id` is particularly useful for queries that constrain that leading column.

### Unique indexes

PostgreSQL automatically creates supporting unique indexes for primary key and unique constraints.

Separate duplicate indexes are therefore unnecessary.

### Index performance considerations

Indexes introduce costs:

- Additional disk storage.
- Increased write operations.
- Index maintenance during inserts, updates and deletes.
- Additional maintenance requirements.

An index should be justified by actual query patterns.

The PostgreSQL implementation includes `EXPLAIN (ANALYZE, BUFFERS)` to inspect query execution.

An index does not guarantee an index scan. PostgreSQL's query planner selects a plan based on statistics, estimated costs and available resources.

## 7. Database Transactions

A transaction groups related database operations into one logical operation.

The ACID properties describe important transaction guarantees.

| Property | Meaning |
|---|---|
| Atomicity | All operations succeed together or are rolled back |
| Consistency | Valid database states are maintained |
| Isolation | Concurrent transactions are controlled |
| Durability | Committed changes survive failures according to database guarantees |

### Order creation transaction

The order creation process performs several dependent operations:

1. Validate the customer.
2. Verify product identifiers.
3. Check product quantities.
4. Lock relevant inventory rows.
5. Create the order.
6. Create order items.
7. Deduct stock.
8. Commit the transaction.

If a product is unavailable, the transaction must fail without retaining partial changes.

### Transaction workflow

    BEGIN
       |
       v
    VALIDATE CUSTOMER
       |
       v
    VALIDATE PRODUCTS
       |
       v
    LOCK INVENTORY
       |
       v
    CREATE ORDER
       |
       v
    INSERT ORDER ITEMS
       |
       v
    UPDATE INVENTORY
       |
       v
    ALL OPERATIONS SUCCESSFUL?
       |
       +---- YES ----> COMMIT
       |
       +---- NO -----> ROLLBACK

The Python implementation uses a transaction context manager.

The JavaScript implementation creates an isolated working snapshot and publishes it only after successful validation.

The C++ implementation uses a copied database state.

The Java implementation uses a dedicated transaction object.

The PostgreSQL implementation uses actual database transactions and row-level locking.

The in-memory implementations demonstrate transaction concepts but do not provide the durability or full concurrency guarantees of PostgreSQL.

## 8. Transaction Isolation and Concurrency

Concurrent database operations can create inconsistent results if they are not properly coordinated.

Consider two customers purchasing the last available product.

Initial inventory:

`stock_quantity = 1`

Without appropriate concurrency control:

- Transaction A reads stock as 1.
- Transaction B reads stock as 1.
- Transaction A deducts one unit.
- Transaction B also attempts to deduct one unit.

Both transactions must not successfully sell the same inventory unit.

### Row-level locking

PostgreSQL uses:

`SELECT ... FOR UPDATE`

This locks selected rows against conflicting modifications until the transaction ends.

The order creation function locks product rows in ascending identifier order.

Consistent lock ordering reduces the likelihood of deadlocks.

### Optimistic concurrency

Optimistic concurrency uses a version number to detect changes.

A transaction reads:

`version = 0`

Before updating, it checks that the version remains unchanged.

A successful update increments the version.

If another transaction has modified the record, the stale operation is rejected.

The JavaScript and Java implementations demonstrate version-based validation. The C++ implementation maintains versions for orders and products.

### Isolation levels

| Isolation level | Main behavior |
|---|---|
| Read Uncommitted | Weakest isolation; PostgreSQL treats it as Read Committed |
| Read Committed | Each statement reads committed data |
| Repeatable Read | Maintains a consistent transaction snapshot |
| Serializable | Provides the strongest isolation guarantee, subject to possible transaction retries |

Serializable transactions may fail with serialization errors. Applications must be prepared to retry appropriate transactions.

## 9. Views, Functions, Procedures and Triggers

These database mechanisms support reusable logic and reporting.

### Views

The `order_summary` view combines customer and order information with calculated totals.

It provides a consistent reporting interface without duplicating stored order information.

### Functions

The `create_order` function:

- Accepts customer and product information.
- Validates input arrays.
- Checks inventory.
- Locks product records.
- Creates order records.
- Deducts inventory.
- Returns the new order identifier.

### Procedures

The `cancel_order` procedure coordinates order cancellation and inventory restoration.

### Triggers

Two triggers are implemented.

| Trigger | Responsibility |
|---|---|
| `trg_validate_order_transition` | Rejects invalid order status changes |
| `trg_audit_order_status` | Records changes in order status |

Triggers are useful for rules that must execute whenever a specific database event occurs.

They should be designed carefully because hidden side effects can complicate debugging and performance analysis.

## 10. Database Query Operations

The PostgreSQL script demonstrates several query categories.

### Retrieval

Retrieves customer order histories, product information and category relationships.

### Aggregation

Calculates:

- Number of orders.
- Total sales.
- Customer lifetime value.
- Product demand.
- Revenue by order status.

### Common Table Expressions

The customer ranking query uses CTEs to separate intermediate calculations.

This improves query readability and supports complex reporting.

### Window functions

`DENSE_RANK()` ranks customers by lifetime order value without requiring additional application processing.

### Validation

Queries inspect:

- Foreign key relationships.
- Constraint definitions.
- Product inventory.
- Order status.
- Orphaned records.

### Query planning

`EXPLAIN ANALYZE` executes a query and reports its actual execution plan and timing.

This supports performance investigation.

## 11. Implementation Comparison

The five source files use different engineering approaches.

| Deliverable | Main approach | Important mechanisms |
|---|---|---|
| Python | Repository-style relational workflow | SQLite, dataclasses, context managers, constraints |
| JavaScript | Event-driven database simulation | Maps, Sets, Promises, events, snapshots |
| C++17 | Relational integrity engine | STL containers, state copying, validation |
| Java 17 | Enterprise domain model | Records, validators, service classes, immutable records |
| PostgreSQL | Persistent relational database | DDL, DML, constraints, indexes, functions, triggers |

### Python implementation

Python uses SQLite to demonstrate an executable relational database.

It includes schema initialization, foreign keys, transaction handling, parameterized queries and reporting.

The context manager provides rollback when an operation raises an exception.

### JavaScript implementation

JavaScript emphasizes event-driven behavior.

The database emits audit events when transactions commit or fail.

A working snapshot separates tentative changes from committed state.

The implementation is intended for a single in-memory service instance. Its transaction guard does not replace database-level locking in a multi-process application.

### C++17 implementation

C++ focuses on explicit domain modeling and state management.

STL maps store entities, while unordered maps and sets implement secondary indexes.

The transaction object provides isolated state changes before publication.

### Java 17 implementation

Java emphasizes enterprise service-layer architecture.

Records represent domain values, validators enforce application rules, and transaction objects coordinate changes.

The design separates validation, state management and reporting responsibilities.

### PostgreSQL implementation

PostgreSQL provides persistent relational storage and database-level integrity enforcement.

It demonstrates actual SQL operations, transactional inventory updates, row locking, triggers and reporting queries.

## 12. Edge Cases and Failure Handling

The implementations cover important failure conditions.

| Failure condition | Expected behavior |
|---|---|
| Duplicate customer email | Reject insertion |
| Missing category | Reject product creation |
| Missing customer | Reject order creation |
| Missing product | Reject order creation |
| Negative price | Reject product creation |
| Negative stock | Reject product creation |
| Zero or negative quantity | Reject order item |
| Duplicate product in an order | Reject the request |
| Insufficient inventory | Roll back the transaction |
| Invalid order transition | Reject the update |
| Stale record version | Reject the concurrent update |
| Broken foreign key | Reject the database operation |
| Empty order | Reject order creation |

### Historical price preservation

An order item stores the purchase price at the time of the transaction.

This prevents subsequent product price modifications from changing historical financial records.

### Inventory restoration

Cancellation restores inventory quantities.

The restoration and order status change must happen in the same transaction to prevent inconsistent inventory.

### Audit records

Order status changes are recorded separately from the current order state.

This provides a history of operational changes without requiring the current order row to store every historical value.

## 13. Security Considerations

Database security requires controls at multiple levels.

### Parameterized queries

Applications should use parameterized SQL rather than constructing queries by concatenating user-provided values.

The Python implementation uses SQLite placeholders.

### Least privilege

Database accounts should receive only the permissions required for their responsibilities.

For example:

- Reporting accounts should have read-only access.
- Application accounts should receive limited data modification permissions.
- Administrative accounts should be restricted.

### Input validation

Application validation rejects malformed values before database operations.

Database constraints provide a second enforcement layer.

### Transaction safety

Financial and inventory changes must be atomic.

Locking and concurrency controls reduce the possibility of inconsistent updates.

### Sensitive information

Passwords, authentication tokens and payment credentials should not be stored as ordinary customer attributes.

Sensitive information requires appropriate encryption, access controls, retention policies and auditing.

### Operational controls

Production deployments should include:

- Encrypted database connections.
- Restricted network access.
- Backup and restoration procedures.
- Database monitoring.
- Query timeout policies.
- Connection pooling.
- Migration control.
- Audit retention.
- Credential rotation.

## 14. Performance and Scalability

Database performance depends on schema design, query patterns, indexes, transaction duration and workload characteristics.

Important considerations include:

1. Avoid retrieving unnecessary columns.
2. Use indexes that match frequent query predicates.
3. Inspect execution plans.
4. Keep transactions short.
5. Avoid unnecessary repeated joins.
6. Use pagination for large result sets.
7. Monitor expensive aggregation queries.
8. Maintain database statistics.
9. Use connection pooling in application services.
10. Partition large tables only when workload evidence justifies it.

The in-memory Python, JavaScript, C++ and Java implementations use copies of database state for transaction isolation demonstrations. Copying the entire state has a cost proportional to the stored data.

A production relational database uses more sophisticated mechanisms, including transaction logs, MVCC, locks and buffer management.

## 15. Limitations of the Implementations

The five implementations demonstrate relational design principles but have different operational boundaries.

| Implementation | Limitation |
|---|---|
| Python | Uses SQLite rather than PostgreSQL |
| JavaScript | In-memory state is not durable |
| C++17 | Does not implement a complete SQL engine |
| Java 17 | Uses in-memory domain services rather than JDBC |
| PostgreSQL | Demonstrates one business domain and a limited operational schema |

The in-memory implementations do not reproduce every database behavior.

In particular, their transaction snapshots are educational models, not replacements for database-managed concurrency control.

The PostgreSQL script is the persistent relational implementation and demonstrates database-side constraints, transactions and locking.

## 16. Execution and Validation

| File | Execution |
|---|---|
| Python | `python database_design.py` |
| JavaScript | `node database_design.js` |
| C++17 | `g++ -std=c++17 -O2 -Wall -Wextra database_design.cpp -o database_design` followed by `./database_design` |
| Java 17 | `javac DatabaseDesign.java` followed by `java DatabaseDesign` |
| PostgreSQL | Execute `database_design.sql` using `psql` |

The expected successful execution includes:

- Creation of customers, categories and products.
- Creation of an order containing multiple products.
- Inventory deduction.
- Order status modification.
- Customer and order reporting.
- Rejection of invalid operations.
- Transaction rollback verification.
- Database integrity validation.

The PostgreSQL implementation additionally demonstrates database constraints, query plans, audit records, row locking and transaction rollback.

The central architectural distinction is that normalized tables establish the structure of information, keys establish relationships, constraints enforce valid data, indexes improve retrieval, and transactions coordinate reliable changes across related records.
