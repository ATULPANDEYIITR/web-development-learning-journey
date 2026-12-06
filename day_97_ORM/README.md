# Object-Relational Mapping: Models, Migrations, Relationships and Queries

## 1. Introduction

Object-Relational Mapping (ORM) is a software engineering technique that connects an application's object-oriented domain model with a relational database.

An application normally represents information through objects, classes, properties and references. A relational database represents information through tables, columns, primary keys and foreign keys.

An ORM provides a mapping between these two representations.

For example, a `User` object can represent a row in the `users` table.

The object property `email` maps to the database column `email`, while the object's identifier maps to the table's primary key.

The central purpose of ORM is to manage this translation while preserving database integrity and application-level domain behavior.

The implementations in this repository examine ORM from five different engineering perspectives:

| Implementation | Primary engineering perspective |
|---|---|
| Python | Object mapping, persistence and database workflow |
| JavaScript | Asynchronous persistence, identity management and Unit of Work |
| C++17 | Metadata-driven mapping and query compilation |
| Java 17 | Enterprise persistence context and lifecycle management |
| PostgreSQL | Relational schema, integrity, migrations and database operations |

The implementations use a common domain involving users, posts, comments and tags.

## 2. Object-Relational Mapping Fundamentals

### 2.1 Object-relational impedance mismatch

Object-oriented applications and relational databases organize information differently.

| Object-oriented representation | Relational representation |
|---|---|
| Class | Table |
| Object | Row |
| Property | Column |
| Object identifier | Primary key |
| Object reference | Foreign key |
| Collection | Relationship |
| Inheritance | Table inheritance or mapping strategy |
| Object persistence | INSERT and UPDATE |
| Object retrieval | SELECT and object hydration |
| Object deletion | DELETE |

This difference is called the object-relational impedance mismatch.

Consider a user who creates multiple posts.

In an object-oriented application, a user can be represented as an object with a collection of posts.

In a relational database, the relationship is represented through the `user_id` foreign key in the `posts` table.

The ORM connects these representations.

### 2.2 Entity and model

An entity is an object representing a persistent business record.

A model defines the structure and rules associated with that entity.

For example:

- `User` represents an application user.
- `Post` represents published or unpublished content.
- `Comment` represents a response associated with a post.
- `Tag` represents a classification assigned to content.

An entity normally has a stable identifier.

The identifier allows an ORM to distinguish two different objects even when their other properties have identical values.

### 2.3 Entity metadata

Entity metadata describes how an object maps to a database table.

Typical metadata includes:

- Entity name.
- Table name.
- Primary key.
- Mapped fields.
- Field types.
- Nullability.
- Relationships.
- Constraints.
- Persistence behavior.

The C++ and Java implementations explicitly register entity metadata.

The JavaScript implementation uses `EntityMetadata` to associate domain classes with relational tables.

The PostgreSQL implementation stores corresponding entity and relationship descriptions in metadata tables.

Metadata-driven mapping makes it possible to build persistence mechanisms without writing separate mapping logic for every entity.

## 3. ORM Models and Entity Relationships

Relationships describe how entities reference one another.

The common domain used by the implementations contains three principal relationships.

### 3.1 One-to-many relationship

One user can create multiple posts.

User
 |
 +---- Post 1
 |
 +---- Post 2
 |
 +---- Post 3


The relationship is implemented through:
- users.id
- posts.user_id
The posts.user_id column references users.id.

The database enforces the relationship using a foreign key.

The Python implementation retrieves posts using posts_by_tag() for classification and get_post() for individual entity retrieval.

The JavaScript implementation provides postsFor(user).

The C++ implementation provides postsForUser(userId).

The Java implementation provides PostRepository.findByAuthor().

The PostgreSQL schema implements the relationship through posts_author_fk.
3.2 Many-to-one relationship
The reverse direction is many-to-one.

Many posts can belong to one user.

Each post has one author, while one author can have multiple posts.

This relationship is represented through the same foreign key.

The direction of navigation differs, but the underlying relational structure does not require another foreign key.
3.3 One-to-many comments
A post can contain multiple comments.
Post
 |
 +---- Comment 1
 |
 +---- Comment 2
 |
 +---- Comment 3


The comments.post_id foreign key identifies the parent post.

Deleting a post cascades to its comments in the database implementation.

The application implementations also demonstrate corresponding relationship handling.
3.4 Many-to-many relationship
A post can have multiple tags, and one tag can belong to multiple posts.

A direct foreign key is insufficient to represent this relationship.

A junction table is required.
Posts                 Post_Tags                 Tags

Post 1  -----------   Post 1, Tag 1   --------  Tag 1

Post 1  -----------   Post 1, Tag 2   --------  Tag 2

Post 2  -----------   Post 2, Tag 1   --------  Tag 1


The junction table contains:
- post_id
- tag_id
A composite primary key prevents duplicate associations.

The Python implementation uses post_tags and attach_tag().

The PostgreSQL implementation enforces the relationship using a composite primary key and two foreign keys.
4. Persistence and Object Hydration
Persistence means transferring an application's object state into durable storage.

The main persistence operations are:
Operation	Database action	ORM responsibility
Create	INSERT	Convert a new object into a row
Read	SELECT	Retrieve and hydrate an object
Update	UPDATE	Persist modified properties
Delete	DELETE	Remove a persistent entity

These operations are commonly called CRUD.
4.1 Object hydration
Hydration is the process of converting a database result into an application object.

For example, a database row containing an identifier, name and email can be converted into a User instance.

The Python get_user() method demonstrates this process.

The JavaScript hydrate() method performs entity construction based on entity type.
4.2 Object serialization
Serialization is the reverse process.

An ORM extracts mapped properties from an object and prepares them for database insertion or updating.

The JavaScript EntityMetadata.toRow() method demonstrates this operation.

The Python implementation performs the mapping through its repository and SQL operations.
4.3 Identity map
An identity map maintains one in-memory object for each persistent entity within a particular persistence context or session.

For example, requesting user 10 twice should return the same managed object rather than constructing two independent objects.

This prevents inconsistent representations of the same database record inside one session.

The Python Session, JavaScript ORMSession, C++ IdentityMap and Java PersistenceContext demonstrate this principle.

An identity map is normally scoped to a session or persistence context rather than shared indiscriminately across all application requests.
5. Persistence Context and Unit of Work
A persistence context tracks the entities currently managed by an ORM.

An entity can move through several lifecycle states.
State	Meaning
Transient	New object not yet persisted
Managed	Object associated with a persistence context
Modified	Managed object whose persistent properties have changed
Removed	Object scheduled for deletion
Detached	Object no longer managed by the context

A typical lifecycle is:
Transient
    |
    v
Managed
    |
    v
Modified
    |
    v
Database synchronization
    |
    v
Managed


Deletion follows another path:
Managed
    |
    v
Removed
    |
    v
DELETE
    |
    v
Detached


5.1 Unit of Work
The Unit of Work pattern collects persistence changes and coordinates their execution.

Instead of independently writing every change immediately, an application can register:
- New entities.
- Modified entities.
- Deleted entities.
The Unit of Work then coordinates the database operations.

The JavaScript implementation provides an explicit UnitOfWork class.

Its commit() method processes pending insertions, updates and deletions.

The implementation also takes snapshots of its in-memory adapter to restore state after a failed operation.

A production relational database should use actual transactions rather than in-memory snapshots.
5.2 Dirty checking
Dirty checking identifies modifications made to managed entities.

An ORM can compare the current entity state against its original state and determine whether an UPDATE is necessary.

The Java implementation models explicit modification tracking through PersistenceContext.markModified().

The Python implementation uses explicit update operations.

The JavaScript implementation uses pending Unit of Work operations.

Dirty checking reduces unnecessary database writes when implemented with appropriate change-tracking mechanisms.
6. Schema Migrations
A database schema changes as an application develops.

A new feature may require:
- A new table.
- A new column.
- A foreign key.
- An index.
- A new constraint.
- A modified relationship.
- A data transformation.
A migration is a controlled, versioned database schema change.
6.1 Migration history
A migration system maintains a record of changes already applied.

A typical migration history is:
Version	Description
1	Create users and posts
2	Create comments and relationships
3	Add version tracking
4	Introduce additional constraints

The database stores migration versions to prevent the same migration from being applied repeatedly.

The Python implementation creates a schema_migrations table and checks the current version before applying each migration.

The JavaScript implementation uses MigrationRegistry.

The C++ implementation uses MigrationManager.

The Java implementation provides a separate migration registry.

The PostgreSQL implementation stores migration history in schema_migrations.
6.2 Forward migrations
A forward migration changes the existing schema into a newer schema.

For example:
Version 1
   |
   v
Create users table
   |
   v
Version 2
   |
   v
Create posts table
   |
   v
Version 3
   |
   v
Add comments table


Migration order matters because later changes may depend on tables or columns created earlier.
6.3 Migration safety
Production migrations require careful planning.

Important considerations include:
- Existing data must remain valid.
- Foreign-key constraints must remain consistent.
- Long-running operations should be evaluated for locking effects.
- Large tables may require staged migrations.
- Schema and application versions must remain compatible during deployment.
- Failed migrations must not be recorded as successful.
- Migration execution should be coordinated to prevent concurrent application.
The examples demonstrate version tracking and ordered execution. Their migration registries are educational implementations, not replacements for a production migration framework.
7. ORM Query Mechanisms
ORM queries allow applications to retrieve and manipulate persistent entities.
7.1 Basic retrieval
An application may retrieve one user by its primary key.

Conceptually:
SELECT id, name, email
FROM users
WHERE id = $1;


The ORM receives the database result and hydrates it into a User object.
7.2 Filtering
Filtering restricts returned records.

Typical conditions include:
- Equality.
- Inequality.
- Numeric comparisons.
- Text matching.
- Date ranges.
- Null checks.
The Java implementation uses PostSpecification to define reusable filtering conditions.

The C++ implementation uses QueryCompiler to construct parameterized SQL.

The JavaScript implementation also provides a query builder.
7.3 Joins
Joins retrieve related information from multiple tables.

For example, retrieving posts and author names requires joining posts and users.

The PostgreSQL implementation demonstrates this through the relationship queries and post_relationship_view.
7.4 Aggregation
Aggregation calculates information across multiple rows.

Examples include:
- Number of posts per user.
- Number of comments per post.
- Number of tags assigned to a post.
The PostgreSQL implementation uses COUNT, GROUP BY, LEFT JOIN and common table expressions.
7.5 Query optimization
ORM convenience does not automatically guarantee efficient database queries.

Important optimization techniques include:
- Indexing frequently filtered columns.
- Selecting only required fields.
- Limiting result sets.
- Avoiding unnecessary joins.
- Using pagination.
- Monitoring generated SQL.
- Avoiding repeated relationship queries.
An especially important problem is the N+1 query problem.

It occurs when an application retrieves a collection of parent entities and then executes another query separately for each parent to retrieve its related entities.

For example, retrieving 100 posts and then separately retrieving comments for each post can result in 101 database queries.

Eager loading, batching and carefully designed joins can reduce this overhead.
8. Lazy Loading and Eager Loading
ORMs can load relationships using different strategies.
8.1 Lazy loading
Lazy loading retrieves related records only when the relationship is accessed.

For example, retrieving a post does not necessarily retrieve its comments.

Comments are retrieved when the application requests them.

Advantages:
- Avoids loading unnecessary relationships.
- Can reduce initial query size.
- Useful when related data is rarely accessed.
Disadvantages:
- Can produce N+1 queries.
- Requires an available persistence context in some ORM implementations.
- Can cause unexpected database operations.
8.2 Eager loading
Eager loading retrieves related entities as part of the initial retrieval operation or through a planned batch query.

Advantages:
- Reduces repeated queries.
- Makes data retrieval more predictable.
- Useful for known reporting and API response requirements.
Disadvantages:
- May retrieve unnecessary records.
- Large joins can duplicate parent data.
- Complex relationship graphs can consume substantial memory.
The Python implementation explicitly loads comments using load_post_comments().

The JavaScript and Java implementations provide relationship-loading operations.

The PostgreSQL implementation demonstrates joins and relationship views.
9. Transactions and Data Integrity
A transaction groups database operations into a single logical unit.

The traditional ACID properties are:
Property	Meaning
Atomicity	All operations succeed or the transaction is rolled back
Consistency	Database constraints remain satisfied
Isolation	Concurrent transactions are controlled
Durability	Committed changes survive failures

For example, creating a post and its related records may require multiple operations.

If one required operation fails, the application may need to roll back the entire transaction.

The Python implementation demonstrates rollback using SQLite transactions.

The JavaScript implementation demonstrates restoration of adapter state after a failed Unit of Work.

The PostgreSQL implementation demonstrates savepoints and transactional execution.

The in-memory C++ and Java repositories illustrate persistence logic but do not provide real database transaction isolation.

A production ORM should coordinate transaction boundaries with the actual database.
10. Referential Integrity and Constraints
Referential integrity ensures that relationships between database records remain valid.

A post must not reference a user that does not exist.

A comment must not reference a nonexistent post.

The database protects these relationships using foreign keys.

Other important constraints include:
- Primary-key uniqueness.
- Unique email addresses.
- Non-null required fields.
- Valid field lengths.
- Positive version numbers.
- Unique relationship combinations.
Application-level validation and database-level constraints serve different purposes.

Application validation provides early and understandable error messages.

Database constraints provide final protection against invalid data, including writes from other applications or concurrent operations.

Both are necessary in a robust persistence system.
11. Optimistic Locking
Optimistic locking controls conflicting updates without requiring an exclusive lock throughout an application's editing process.

An entity maintains a version number.

For example:
Record	Version
Post 10	1

A user retrieves version 1.

Another user updates the same post, producing version 2.

The first user's later update still expects version 1.

The database rejects the stale update.

Conceptually:
UPDATE posts
SET title = $1,
    version = version + 1
WHERE id = $2
  AND version = $3;


If no record is updated, the expected version is stale or the entity does not exist.

The C++ implementation demonstrates version checking in updatePost().

The Java implementation uses OptimisticLockException.

The PostgreSQL implementation enforces version increments through triggers and provides a version-aware update function.

Optimistic locking is useful when conflicting updates are relatively uncommon.
12. Repository Pattern and Service Layer
The Repository pattern separates persistence operations from application business logic.

A repository provides methods for retrieving, inserting, updating and deleting entities.

Examples include:
- UserRepository
- PostRepository
- CommentRepository
A service layer coordinates business operations across repositories.

For example, a post service may:
1. Retrieve a post.
2. Validate the requested change.
3. Verify the expected version.
4. Update the entity.
5. Persist the change.
6. Return the updated entity.
The Java implementation explicitly separates repositories, PostService and PersistenceContext.

This separation improves maintainability and testability.

It also prevents application business logic from becoming tightly coupled to individual SQL statements.
13. Implementation Analysis
13.1 Python
The Python implementation uses sqlite3 and dataclasses.

It provides a lightweight object-relational persistence layer without requiring an external package.

Important mechanisms include:
- Dataclass-based entity definitions.
- Session-based persistence operations.
- Identity-map management.
- Object hydration.
- One-to-many relationship retrieval.
- Many-to-many associations.
- Versioned schema migrations.
- Parameterized SQL.
- Transaction rollback.
- Cascading deletion.
The implementation is useful for understanding how ORM functionality can be constructed using lower-level database operations.

It is not a complete general-purpose ORM.
13.2 JavaScript
The JavaScript implementation emphasizes asynchronous application behavior.

Its persistence adapter is an in-memory relational simulation.

The EntityMetadata class describes entity-to-table mappings.

The ORMSession manages entity hydration and identity.

The UnitOfWork coordinates pending changes.

The QueryBuilder generates parameterized query structures.

The event system reports persistence and deletion events.

This design illustrates how an ORM can coordinate asynchronous persistence operations while separating application entities from storage infrastructure.

The in-memory adapter is intended for architectural demonstration, not durable production storage.
13.3 C++17
The C++ implementation emphasizes explicit domain modeling and metadata-driven engineering.

It uses:
- Structures for domain entities.
- Enumerations for entity states and relationship types.
- A metadata registry.
- STL maps and sets.
- A query compiler.
- An identity map.
- An optimistic-locking mechanism.
- A migration manager.
- A relational repository simulation.
The query compiler validates identifiers and operators separately from parameter values.

This distinction is important for preventing SQL injection when the compiler is connected to an actual database driver.

The implementation uses in-memory storage, so its persistence operations demonstrate ORM architecture rather than real SQL execution.
13.4 Java 17
The Java implementation adopts an enterprise-oriented architecture.

It separates:
- Domain entities.
- Metadata definitions.
- Persistence context.
- Repository interfaces.
- Repository implementations.
- Query specifications.
- Service classes.
- Migration management.
Java records provide immutable metadata structures.

Collections provide managed entity storage.

Streams provide filtering and reporting operations.

The persistence context models entity lifecycle and identity management.

Optimistic locking detects stale updates.

The architecture demonstrates how persistence concerns can be separated from enterprise business operations.

The repository implementations use in-memory storage rather than an external database connection.
13.5 PostgreSQL
The PostgreSQL implementation demonstrates actual relational database mechanisms.

It includes:
- A dedicated schema.
- Entity tables.
- Primary and foreign keys.
- One-to-many relationships.
- Many-to-many relationships.
- Entity metadata.
- Relationship metadata.
- Migration history.
- Indexes.
- Views.
- Common table expressions.
- Functions.
- Procedures.
- Triggers.
- Transactions.
- Savepoints.
- Optimistic locking.
- Audit records.
- Referential-integrity checks.
Unlike the in-memory application implementations, this script creates and operates on actual PostgreSQL tables.
14. ORM Terminology
Term	Definition
ORM	Mapping between application objects and relational data
Entity	Object representing a persistent record
Model	Definition of application data and associated rules
Mapping	Association between object properties and database columns
Metadata	Information describing an entity's database representation
Hydration	Conversion of database results into objects
Serialization	Conversion of object properties into database values
Persistence	Storing application data in durable storage
Session	Context coordinating database operations
Persistence context	Management environment for persistent entities
Identity map	Mechanism ensuring one managed instance per entity identity
Unit of Work	Mechanism coordinating multiple persistence changes
Dirty checking	Detection of modified entity properties
Migration	Versioned database schema change
Repository	Abstraction for entity retrieval and persistence
Lazy loading	Loading related entities when accessed
Eager loading	Loading related entities as part of a planned retrieval operation
Referential integrity	Enforcement of valid relationships between records
Optimistic locking	Detection of conflicting updates through version checking
Query builder	Programmatic construction of database queries
N+1 problem	Excessive queries caused by repeatedly loading relationships

15. Security and Performance Considerations
ORM implementations must address security and performance at both application and database levels.
Security controls
- Use parameterized queries for all external values.
- Validate query identifiers and operators against known metadata.
- Enforce authorization independently of ORM object access.
- Apply database constraints to protect persistent data.
- Restrict database account permissions.
- Avoid exposing sensitive fields unnecessarily.
- Validate user input before persistence.
- Use transactions for operations requiring atomicity.
- Protect migration execution privileges.
- Avoid constructing SQL through untrusted string concatenation.
An ORM does not automatically prevent every form of injection or unauthorized access.
Performance controls
- Index frequently queried foreign keys.
- Use pagination for large result sets.
- Avoid retrieving unused relationships.
- Apply eager loading when it prevents repeated queries.
- Monitor generated SQL.
- Avoid unnecessary updates.
- Use bulk operations when appropriate.
- Keep persistence contexts reasonably scoped.
- Evaluate transaction duration and database locking.
- Use connection pooling in production database applications.
16. Limitations of the Implementations
The five source implementations are educational models with different levels of database integration.
Capability	Python	JavaScript	C++17	Java 17	PostgreSQL
Entity models	Yes	Yes	Yes	Yes	Tables
Metadata mapping	Basic	Yes	Yes	Yes	Metadata tables
Identity map	Yes	Yes	Yes	Yes	Not applicable as an application context
Relationships	Yes	Yes	Yes	Yes	Yes
Migrations	Executable	Simulated	Simulated	Simulated	Version tracking
Query execution	SQLite	In-memory	In-memory	In-memory	PostgreSQL
Query compilation	SQL operations	Yes	Yes	Specification-based	SQL
Transactions	Yes	In-memory rollback	Not implemented	Not implemented	Yes
Optimistic locking	Not implemented	Not implemented	Simulated	Simulated	Yes

The Python implementation provides real SQLite persistence.

The PostgreSQL implementation provides real relational persistence.

The JavaScript, C++ and Java implementations focus on the internal architecture and behavior of ORM components.

The migration registries in the application implementations demonstrate version ordering and duplicate prevention. They do not execute real database DDL.

A production ORM also requires database-driver integration, connection management, robust transaction handling, schema compatibility checks, concurrency controls and operational monitoring.
17. Execution and Verification
The Python source requires Python 3.10 or later and uses only the standard library.

The JavaScript source requires Node.js 18 or later and uses only built-in modules.

The C++ source requires a compiler supporting C++17.

The Java source requires Java 17.

The PostgreSQL script requires PostgreSQL 15 or later.

The PostgreSQL script drops and recreates the orm_demo schema. It must therefore be executed against a database where replacing that schema is acceptable.

The source files include executable demonstrations and assertions for important behaviors, including:
- Entity creation.
- Entity retrieval.
- Identity-map consistency.
- Relationship retrieval.
- Many-to-many association handling.
- Query construction.
- Migration version handling.
- Invalid foreign-key rejection.
- Transaction rollback.
- Optimistic locking.
- Cascading deletion.
- Database integrity.
The five implementations collectively illustrate how object models, persistence contexts, relational schemas, migrations, relationships and queries cooperate to support reliable data management.
