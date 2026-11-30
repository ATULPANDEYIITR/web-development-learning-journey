# REST API Design: Resources, CRUD, HTTP Methods, Status Codes, Pagination, Filtering, and Sorting

## 1. Introduction

REST API design defines a consistent interface through which applications exchange resources over HTTP.

A REST-style API exposes identifiable resources through URLs and uses HTTP methods to describe operations on those resources.

This implementation models an enterprise product management API. It demonstrates resource identification, CRUD operations, HTTP semantics, request validation, status codes, pagination, filtering, sorting, concurrency handling, database persistence, and request auditing.

The five implementations provide different engineering perspectives:

| Implementation | Primary engineering perspective |
|---|---|
| Python | Resource repository, service layer, HTTP server, and request processing |
| JavaScript | Asynchronous HTTP processing, event-driven resource management, and immutable objects |
| C++17 | Resource lifecycle, domain modeling, and efficient query processing |
| Java 17 | Enterprise service architecture, immutable records, and policy-based processing |
| PostgreSQL | Relational resource persistence, integrity constraints, transactions, and reporting |

## 2. REST Architectural Concepts

### 2.1 Representational State Transfer

REST is an architectural style for distributed systems.

Its central concepts include:

- Resources identified through URLs.
- Representations exchanged between clients and servers.
- Stateless request processing.
- A uniform interface.
- Cache-related HTTP semantics.
- Layered system architecture.

A REST API does not expose internal database tables directly. It exposes application resources through a defined interface.

For example:

| URL | Resource |
|---|---|
| `/api/v1/products` | Product collection |
| `/api/v1/products/{id}` | Individual product |
| `/health` | Service health resource |

The collection represents multiple products. The individual endpoint identifies one particular product.

### 2.2 Resource Identification

A resource is an identifiable application entity.

The product resource contains:

| Attribute | Purpose |
|---|---|
| `id` | Unique resource identifier |
| `name` | Product name |
| `category` | Product classification |
| `price` | Product price |
| `stock` | Available inventory |
| `created_at` | Resource creation timestamp |
| `updated_at` | Last modification timestamp |
| `version` | Resource modification version |
| `state` | Resource lifecycle state |

A resource identifier should remain stable when its descriptive attributes change.

For example, changing a product name should not change its resource identifier.

### 2.3 Resource Representation

A resource representation communicates resource data between the client and server.

The implementations use JSON-compatible representations.

A product representation conceptually contains:

- Identifier
- Name
- Category
- Price
- Stock
- Creation timestamp
- Modification timestamp
- Version

JSON is a representation format, not the REST architecture itself.

The API can theoretically expose other representations without changing the underlying resource identity.

## 3. CRUD Operations

CRUD describes four fundamental resource operations.

| Operation | Purpose | Typical HTTP method |
|---|---|---|
| Create | Create a resource | POST |
| Read | Retrieve a resource | GET |
| Update | Replace or modify a resource | PUT or PATCH |
| Delete | Remove or deactivate a resource | DELETE |

### 3.1 Create

Endpoint:

`POST /api/v1/products`

The client submits a product representation.

The server:

1. Parses the request.
2. Validates the supplied fields.
3. Creates a unique identifier.
4. Stores the resource.
5. Returns the created representation.

Expected successful response:

`201 Created`

A `Location` header identifies the newly created resource.

The Python, JavaScript, C++, and Java implementations generate resource identifiers. PostgreSQL uses UUID generation through `gen_random_uuid()`.

### 3.2 Read

Collection retrieval:

`GET /api/v1/products`

Individual retrieval:

`GET /api/v1/products/{id}`

GET retrieves resource representations without intentionally changing the resource.

A successful individual retrieval returns `200 OK`.

An identifier that does not correspond to an accessible resource returns `404 Not Found`.

GET is a safe HTTP method because its intended semantics do not modify server state.

### 3.3 Update Using PUT

Endpoint:

`PUT /api/v1/products/{id}`

PUT represents replacement of the target resource's current state.

The implementation requires all four product attributes:

- Name
- Category
- Price
- Stock

An incomplete replacement request is rejected.

PUT is idempotent in its intended HTTP semantics: repeating the same complete replacement should leave the resource in the same requested state.

The resource version can still increase when repeated update requests are processed. This implementation uses versioning to identify individual modifications.

### 3.4 Partial Update Using PATCH

Endpoint:

`PATCH /api/v1/products/{id}`

PATCH applies partial modifications.

For example, changing stock does not require resubmitting the product name, category, and price.

A PATCH request may contain:

- A stock change.
- A price change.
- A category change.
- Multiple field changes.

An empty PATCH request is rejected.

PATCH is not inherently idempotent. Its behavior depends on the patch document and operations being applied. The implementations use straightforward field replacement, which can be idempotent for identical requests.

### 3.5 Delete

Endpoint:

`DELETE /api/v1/products/{id}`

DELETE removes or deactivates the identified resource.

The expected successful status is:

`204 No Content`

The PostgreSQL implementation uses soft deletion through a lifecycle state. This preserves resource history and avoids immediate physical deletion.

A deleted resource is excluded from ordinary retrieval and collection queries.

## 4. HTTP Methods and Their Semantics

HTTP methods define the intended operation on a resource.

| Method | Safe | Idempotent | Typical purpose |
|---|---|---|---|
| GET | Yes | Yes | Retrieve resources |
| POST | No | No | Create resources or process commands |
| PUT | No | Yes | Replace a resource |
| PATCH | No | Not inherently | Partially modify a resource |
| DELETE | No | Yes | Delete a resource |

Two important distinctions are:

**Safety:** A safe method is intended to retrieve information without requesting a state modification.

**Idempotency:** An idempotent operation has the same intended effect when performed repeatedly with the same request.

These properties are useful when designing retry behavior, network failure handling, and client integrations.

POST operations that create resources may require an idempotency-key mechanism when clients need protection against duplicate creation after uncertain network outcomes. Such a mechanism is not implemented in these demonstration servers.

## 5. HTTP Status Codes

HTTP status codes communicate the result of request processing.

### 5.1 Successful Responses

| Code | Name | Application |
|---|---|---|
| 200 | OK | Successful retrieval or update |
| 201 | Created | Successful resource creation |
| 204 | No Content | Successful deletion without a response body |

### 5.2 Client Error Responses

| Code | Name | Application |
|---|---|---|
| 400 | Bad Request | Invalid request structure or parameters |
| 401 | Unauthorized | Missing or invalid authentication |
| 403 | Forbidden | Insufficient authorization |
| 404 | Not Found | Resource or endpoint unavailable |
| 405 | Method Not Allowed | Unsupported method for an endpoint |
| 409 | Conflict | Resource version conflict |
| 422 | Unprocessable Content | Syntactically valid but invalid resource data |
| 429 | Too Many Requests | Request rate limit exceeded |

### 5.3 Server Error Responses

| Code | Name | Application |
|---|---|---|
| 500 | Internal Server Error | Unexpected server failure |

A server should not expose database credentials, internal stack traces, filesystem locations, or other sensitive implementation details in error responses.

### 5.4 Status Code Selection

A distinction between 400 and 422 is useful.

- `400` indicates that the request cannot be processed because its structure or parameters are invalid.
- `422` indicates that the request content has been understood but violates resource validation rules.

For example, malformed JSON results in 400. A negative product price results in 422.

A 409 response is appropriate when a modification conflicts with the current resource version.

## 6. API Request and Response Structure

### 6.1 Request Components

An HTTP request generally contains:

- Request method
- Request target
- HTTP headers
- Optional request body

Example request target:

`/api/v1/products?page=1&pageSize=10`

The method identifies the operation. The URL identifies the resource or collection and its query parameters.

### 6.2 Request Headers

Important headers include:

| Header | Purpose |
|---|---|
| Content-Type | Identifies request representation format |
| Accept | Specifies acceptable response representations |
| Authorization | Carries authentication credentials |
| Content-Length | Indicates request body size |
| If-Match | Supports conditional modification |
| ETag | Identifies a particular representation version |
| Location | Identifies a newly created resource |

The JavaScript implementation uses an ETag containing the resource version and accepts a matching `If-Match` value for conditional updates.

The Python implementation exposes resource versions in representations. The C++ and Java implementations demonstrate version checks at the service or domain level.

The PostgreSQL functions use expected-version parameters.

A production API should use a consistent conditional-request contract. Standard HTTP ETags should be treated as opaque validators rather than assuming every ETag is a numeric version.

### 6.3 Response Structure

A JSON response normally contains:

- HTTP status code.
- Response headers.
- Optional representation body.

A successful creation should identify the new resource.

A successful deletion returning 204 should not contain a response body.

Error responses should provide a consistent error structure with a useful message and, where appropriate, validation details.

## 7. API Versioning

The implementations use:

`/api/v1/products`

Versioning provides a controlled interface for managing changes.

Common approaches include:

| Approach | Example |
|---|---|
| URI versioning | `/api/v1/products` |
| Header versioning | Custom version header |
| Media-type versioning | Versioned media type |

URI versioning is straightforward for clients, routing, monitoring, and documentation.

An API version should represent a meaningful contract boundary rather than every internal implementation change.

Breaking changes may include:

- Removing an existing field.
- Changing a field's meaning.
- Changing response structure.
- Changing required request attributes.
- Changing endpoint behavior incompatibly.

Backward-compatible additions generally do not require a new major API version.

## 8. Pagination

Pagination divides a large collection into smaller response segments.

Instead of returning every product, a client requests a particular page.

Example:

`GET /api/v1/products?page=1&pageSize=10`

The implementations support page-based pagination.

### 8.1 Pagination Parameters

| Parameter | Description | Example |
|---|---|---|
| `page` | Requested page number | 1 |
| `pageSize` | Maximum records per page | 10 |
| `offset` | Number of records skipped | 10 |
| `limit` | Maximum records returned | 10 |

The offset calculation is:

`offset = (page - 1) × pageSize`

For page 3 with a page size of 10:

`offset = (3 - 1) × 10 = 20`

The third page starts after the first 20 matching records.

### 8.2 Pagination Response Metadata

The implementations return metadata containing:

| Attribute | Meaning |
|---|---|
| `page` | Current page |
| `pageSize` | Maximum records per page |
| `totalItems` | Number of matching resources |
| `totalPages` | Total number of pages |
| `items` | Resources on the requested page |

The total-page calculation is:

`totalPages = ceiling(totalItems / pageSize)`

If there are 45 matching records and the page size is 10, there are five pages.

An out-of-range page returns an empty item collection.

### 8.3 Pagination Limitations

Offset pagination has performance limitations for very large datasets.

Large offsets may require the database to scan or discard many rows.

Concurrent insertions and deletions can also cause records to appear on different pages between requests.

Cursor pagination provides an alternative.

A cursor represents a position in an ordered dataset. For example, the API may use the last retrieved product identifier and creation timestamp to identify the next page.

A stable ordering key is essential for consistent pagination.

The provided implementations use offset pagination to demonstrate its mechanics. Cursor pagination is not implemented.

## 9. Filtering

Filtering restricts a collection to resources matching specified conditions.

Example:

`GET /api/v1/products?category=Hardware`

Supported filters include:

| Parameter | Purpose |
|---|---|
| `category` | Match product category |
| `search` | Search product name or category |
| `min_price` | Minimum acceptable price |
| `max_price` | Maximum acceptable price |

A combined request may use:

`GET /api/v1/products?category=Hardware&min_price=10000&max_price=150000`

Filtering should occur before pagination.

The correct processing sequence is:

Request parameters

→ Validation

→ Filtering

→ Sorting

→ Pagination

→ Response construction

If pagination occurs before filtering, the response may contain fewer records than expected and produce incorrect pagination metadata.

### 9.1 Filter Validation

The implementations reject:

- Negative minimum prices.
- Negative maximum prices.
- Minimum prices exceeding maximum prices.
- Invalid numeric parameters.
- Unsupported filtering values where applicable.

Filtering parameters should be explicitly defined by the API contract.

Arbitrary database field names should not be accepted from clients.

## 10. Sorting

Sorting determines the order in which resources appear.

Example:

`GET /api/v1/products?sortBy=price&order=asc`

Supported sorting attributes include:

- Name
- Category
- Price
- Stock
- Creation timestamp

### 10.1 Sorting Direction

| Value | Behavior |
|---|---|
| `asc` | Ascending order |
| `desc` | Descending order |

Ascending price order places lower-priced resources first.

Descending price order places higher-priced resources first.

### 10.2 Sorting Validation

Sorting should use an explicit allowlist.

The implementations reject unsupported sorting attributes and directions.

This is important because directly inserting user-supplied column names into SQL can create SQL injection vulnerabilities.

PostgreSQL uses conditional ordering expressions instead of interpolating arbitrary client input into SQL statements.

### 10.3 Deterministic Ordering

Two products may have identical prices or names.

A secondary identifier provides a stable tie-breaker.

For example:

`ORDER BY price ASC, product_id ASC`

This reduces inconsistent pagination when primary sorting values are equal.

## 11. Request Processing Architecture

The implementations separate responsibilities into logical layers.

### 11.1 Architectural Components

| Component | Responsibility |
|---|---|
| HTTP Controller | Receives and routes requests |
| Validator | Validates input and business constraints |
| Service | Coordinates resource operations |
| Repository | Stores and retrieves resources |
| Domain Model | Represents application resources |
| Response Handler | Constructs HTTP responses |

### 11.2 Request Lifecycle

Client

→ HTTP Request

→ Routing

→ Request Parsing

→ Validation

→ Service Layer

→ Repository

→ Resource Processing

→ Response Construction

→ HTTP Response

This separation prevents HTTP handling, validation, business rules, and persistence from becoming tightly coupled.

### 11.3 Python Implementation

The Python implementation uses:

- `dataclasses` for resource and response structures.
- `Enum` for HTTP status representation.
- Dictionaries for resource storage.
- `RLock` for repository-level synchronization.
- `ThreadingHTTPServer` for concurrent request handling.
- `BaseHTTPRequestHandler` for HTTP request processing.
- Custom exceptions for API failures.
- Standard-library JSON parsing.
- Assertions for repository testing.

The repository separates resource storage from HTTP routing.

The service layer validates incoming resource data before persistence.

The HTTP handler translates application errors into appropriate status codes.

The implementation also imposes request-body and page-size limits.

Its storage is in-memory, so resources are lost when the process terminates.

### 11.4 JavaScript Implementation

The JavaScript implementation uses:

- Node.js HTTP server.
- ES classes.
- Private class fields.
- `Map` for resource storage.
- `EventEmitter` for resource lifecycle events.
- `async` and `await` for request-body processing.
- Immutable resource representations.
- `URLSearchParams` for query parameter processing.
- UUID generation through the crypto module.

The event-driven model separates resource operations from lifecycle notifications.

The events include:

- `product.created`
- `product.updated`
- `product.deleted`

The HTTP server uses asynchronous request-body consumption and explicit body-size limits.

Resource objects are frozen to reduce accidental mutation.

The in-memory repository is suitable for demonstration, not multi-process persistence.

### 11.5 C++17 Implementation

The C++17 implementation emphasizes explicit domain modeling.

It uses:

- Structures for product and request representations.
- Enumerations for HTTP methods and resource states.
- `std::optional` for partially supplied fields.
- `std::map` for resource storage.
- `std::vector` for filtered collections.
- `std::set` for supported sorting attributes.
- STL algorithms for filtering and sorting.
- Custom exceptions for HTTP-related failures.

The repository validates changes before replacing stored resource state.

This avoids partially applying invalid modifications.

The resource version provides a basic optimistic concurrency mechanism.

The implementation separates resource operations from controller-level HTTP semantics.

### 11.6 Java 17 Implementation

The Java implementation follows an enterprise-oriented architecture.

It uses:

- Records for immutable domain structures.
- Interfaces for repository abstraction.
- Enums for methods, statuses, lifecycle states, and sorting policies.
- `HashMap` for the in-memory repository.
- Streams for filtering and collection processing.
- Comparator policies for sorting.
- Custom exceptions for application failures.
- Synchronized service operations for update coordination.

The repository interface allows the storage implementation to be replaced without changing the service contract.

The immutable product record prevents uncontrolled changes to resource attributes.

The service layer coordinates validation, concurrency checks, and state transitions.

The sample implementation uses in-memory storage rather than an external persistence framework.

## 12. Concurrency and Resource Versioning

Concurrent modifications occur when multiple clients attempt to modify the same resource.

Consider the following sequence:

1. Client A retrieves product version 1.
2. Client B retrieves product version 1.
3. Client A modifies the product.
4. The server stores version 2.
5. Client B submits an update based on version 1.

Without concurrency control, Client B could overwrite Client A's changes.

The implementations use an expected-version comparison.

The modification succeeds only when the expected version matches the current resource version.

Otherwise, the server returns:

`409 Conflict`

The PostgreSQL implementation uses `SELECT ... FOR UPDATE` to lock the selected resource row during the version check and update.

For a production HTTP interface, conditional requests using ETags and `If-Match` provide a standardized mechanism.

A failed precondition using an ETag normally produces `412 Precondition Failed`, while a domain-level version conflict may use 409.

## 13. Security Considerations

REST APIs require security controls at multiple layers.

### 13.1 Authentication

Authentication verifies the identity of the requesting client.

Common enterprise authentication approaches include:

- OAuth 2.0 access tokens.
- OpenID Connect.
- Mutual TLS.
- Service credentials.

The demonstration servers do not implement actual authentication.

### 13.2 Authorization

Authorization determines which operations an authenticated client may perform.

The PostgreSQL implementation models three client roles:

| Role | Access |
|---|---|
| ADMIN | Read and write |
| PRODUCT_MANAGER | Read and write |
| READ_ONLY | Read-only |

The `client_can_write()` function evaluates whether a client is eligible for write operations.

The authorization model is illustrative. A production system must derive client identity from verified authentication credentials, not trust an arbitrary client identifier supplied by an external caller.

### 13.3 Input Validation

The implementations validate:

- String lengths.
- Required fields.
- Numeric values.
- Non-negative prices.
- Non-negative stock.
- Pagination boundaries.
- Sorting fields.
- Sorting directions.
- Request body sizes.

Validation should occur before persistence.

Database constraints provide an additional integrity layer.

### 13.4 SQL Injection Prevention

SQL injection occurs when untrusted input changes the intended structure of a SQL statement.

The PostgreSQL implementation uses typed function parameters and fixed SQL expressions.

A production implementation using dynamically constructed SQL must use parameterized statements for values and strict allowlists for identifiers.

### 13.5 Rate Limiting

Rate limiting controls request volume.

A production API may apply:

- Requests per client.
- Requests per IP address.
- Concurrent connection limits.
- Endpoint-specific quotas.

The demonstration implementations define the relevant HTTP status code but do not implement a complete distributed rate limiter.

### 13.6 Transport Security

Production API traffic should use HTTPS.

TLS protects information exchanged between clients and servers.

Sensitive request data should not be exposed through URL query parameters, application logs, or unprotected transport.

### 13.7 Error Handling

Error messages should communicate the failure without exposing internal details.

The implementations return generic messages for unexpected server failures.

Production systems should also use structured logging, request identifiers, monitoring, and security event auditing.

## 14. PostgreSQL Data Architecture

The SQL implementation models REST API operations through relational structures.

### 14.1 Database Entities

| Entity | Responsibility |
|---|---|
| `products` | Main resource data |
| `api_clients` | API client identities and roles |
| `api_requests` | Request audit records |
| `product_history` | Resource modification history |

### 14.2 Relationships

The logical domain relationship is:

API Client

→ API Request

→ Product Resource

→ Product History

The request audit table identifies the client, method, resource, status code, and request result.

The product history table records resource versions and lifecycle transitions.

### 14.3 Integrity Constraints

The database uses:

- Primary keys.
- Foreign keys.
- Unique constraints.
- Check constraints.
- Enumerated types.
- Non-null constraints.
- Default values.

These constraints prevent invalid database states even when requests originate outside the demonstration API.

### 14.4 Triggers

The timestamp trigger automatically updates the modification timestamp and increments the resource version.

The history trigger records resource creation and modification events.

This centralizes important integrity behavior at the database layer.

### 14.5 Functions

The SQL functions implement:

| Function | Responsibility |
|---|---|
| `create_product` | Resource creation |
| `get_product` | Resource retrieval |
| `replace_product` | Full resource replacement |
| `patch_product` | Partial resource modification |
| `delete_product` | Resource soft deletion |
| `list_products` | Filtering, sorting, and pagination |
| `client_can_write` | Write authorization evaluation |

The functions return status information where appropriate.

The collection function returns resource attributes and pagination metadata.

### 14.6 Views

`api_usage_report` aggregates API request counts by HTTP method, status, and request state.

`product_statistics` aggregates product counts, inventory quantities, average prices, and inventory value.

These views separate reporting queries from the underlying transactional operations.

## 15. Performance Considerations

API performance depends on request processing, storage access, filtering, sorting, serialization, and network transfer.

### 15.1 In-Memory Implementations

The Python and JavaScript implementations use dictionary-like resource storage.

The C++ implementation uses `std::map`, providing logarithmic lookup by identifier.

The Java implementation uses `HashMap`, providing average constant-time lookup under normal hash distribution.

The in-memory filtering and sorting implementations operate on the complete resource collection.

Their primary costs are:

| Operation | Typical complexity |
|---|---|
| Hash-based identifier lookup | O(1) average |
| Tree-based identifier lookup | O(log n) |
| Full collection filtering | O(n) |
| Full collection sorting | O(n log n) |
| Page slicing after sorting | O(k) |

Here, `n` represents the number of stored resources and `k` represents the page size.

### 15.2 Database Indexes

PostgreSQL defines indexes for:

- Active product categories.
- Active product prices.
- Active creation timestamps.
- Active product names.
- Client request history.
- HTTP status reporting.
- Product modification history.

Partial indexes restrict certain indexes to active products.

This can reduce index size and improve queries that consistently exclude deleted resources.

Indexes introduce storage and write-maintenance costs. Their usefulness should be evaluated against actual query patterns.

### 15.3 Database Pagination

PostgreSQL uses `LIMIT` and `OFFSET`.

Offset pagination is convenient for moderate-sized collections.

For large datasets, keyset pagination can reduce scanning costs.

### 15.4 Sorting Performance

Sorting a complete in-memory collection costs O(n log n).

Database sorting can use suitable indexes when query ordering matches index definitions.

A database optimizer may still choose another execution strategy based on data distribution and query selectivity.

### 15.5 Response Size

Page-size limits prevent excessively large responses.

Production APIs should also consider:

- Maximum response payload size.
- Compression.
- Connection pooling.
- Query execution timeouts.
- Caching.
- Database connection limits.

## 16. Failure Handling and Edge Cases

The implementations cover several operational failure conditions.

| Failure | Expected behavior |
|---|---|
| Missing required fields | Reject request |
| Malformed JSON | Return 400 |
| Invalid price | Return 422 |
| Negative stock | Reject modification |
| Invalid page number | Return 400 |
| Excessive page size | Return 400 |
| Invalid sort field | Return 400 |
| Unsupported HTTP method | Return 405 |
| Missing resource | Return 404 |
| Unauthorized write | Return 403 |
| Stale resource version | Return 409 |
| Unexpected application exception | Return 500 |

Other important production considerations include:

- Network timeouts.
- Duplicate POST requests.
- Database connection failures.
- Transaction rollback.
- Partial failures in external services.
- Concurrent deletion.
- Rate-limit exhaustion.
- Request replay.
- Pagination consistency.
- Resource ownership and tenant isolation.

A production implementation should also distinguish authentication failure from authorization failure.

## 17. Implementation Differences

Although the implementations follow the same resource contract, they use different engineering mechanisms.

| Concern | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Resource storage | Dictionary | Map | std::map | HashMap | Relational table |
| Validation | Validator class | Validator class | Validator class | Validator class | Constraints and functions |
| Concurrency | RLock | Event loop and synchronous repository operations | Single-threaded demonstration | Synchronized service | Row-level locks and transactions |
| Resource model | Dataclass | Frozen object | Struct | Record | Table row |
| Error handling | Custom exception | Custom exception | Custom exception | Custom exception | SQL status and exceptions |
| Pagination | List slicing | Array slicing | Vector slicing | List slicing | LIMIT and OFFSET |
| Sorting | Key function | Comparator | STL comparator | Comparator policy | Conditional ORDER BY |
| History | Not persisted | Events | Not persisted | Not persisted | History table and trigger |

These differences illustrate that a REST contract does not require one particular programming language or storage technology.

The externally visible resource semantics should remain consistent across implementations.

## 18. Testing Strategy

REST API testing should verify both successful behavior and failure conditions.

### 18.1 Functional Tests

| Test | Expected result |
|---|---|
| Create valid product | 201 |
| Retrieve existing product | 200 |
| Replace existing product | 200 |
| Partially update product | 200 |
| Delete existing product | 204 |
| Retrieve deleted product | 404 |
| Retrieve unknown identifier | 404 |
| Submit invalid price | 422 |
| Submit empty PATCH | 400 |
| Submit stale resource version | 409 |

### 18.2 Collection Tests

Test:

- Default pagination.
- First and last pages.
- Out-of-range pages.
- Maximum page size.
- Category filtering.
- Text filtering.
- Minimum and maximum prices.
- Ascending sorting.
- Descending sorting.
- Equal sorting values.
- Combined filtering and sorting.

### 18.3 Security Tests

Test:

- Invalid authentication.
- Unauthorized write requests.
- Invalid client roles.
- Oversized request bodies.
- Malformed JSON.
- Unexpected request fields.
- SQL injection attempts.
- Excessive request rates.
- Sensitive error disclosure.

### 18.4 Database Tests

Test:

- Primary key enforcement.
- Foreign key enforcement.
- Check constraints.
- Trigger execution.
- Transaction rollback.
- Concurrent modifications.
- History consistency.
- Index usage.

The Python, JavaScript, C++, and Java programs include executable demonstration scenarios covering the core resource lifecycle and important validation failures.

The PostgreSQL script includes sample operations, validation queries, reporting queries, transaction processing, and query-plan inspection.

## 19. Practical REST API Design Decisions

A reliable API contract should make the following decisions explicit:

| Design area | Implementation decision |
|---|---|
| Resource identification | Stable UUID |
| Collection endpoint | `/api/v1/products` |
| Individual endpoint | `/api/v1/products/{id}` |
| Representation | JSON |
| Create method | POST |
| Retrieval method | GET |
| Replacement method | PUT |
| Partial modification | PATCH |
| Deletion method | DELETE |
| Successful creation | 201 |
| Successful retrieval | 200 |
| Successful deletion | 204 |
| Validation failure | 400 or 422 |
| Missing resource | 404 |
| Version conflict | 409 |
| Pagination | Page and page size |
| Filtering | Category, search, price range |
| Sorting | Allowlisted fields and directions |
| Concurrency | Resource version checks |
| Persistence | PostgreSQL relational model |
| Auditability | Request records and product history |

The API contract should be documented independently of the internal repository implementation.

This permits the underlying database, application language, or deployment architecture to change without unnecessarily changing client integrations.

## 20. Important Distinctions

| Concept | Meaning |
|---|---|
| REST | Architectural style for distributed resource-oriented systems |
| REST API | Interface exposing application capabilities through REST-style constraints |
| Resource | Identifiable application entity |
| Representation | Data exchanged to describe a resource |
| URI | Identifier or address of a resource |
| HTTP method | Intended operation on a resource |
| CRUD | Create, Read, Update, and Delete operations |
| Status code | Result classification of an HTTP request |
| Pagination | Division of collection results |
| Filtering | Restriction of collection results |
| Sorting | Ordering of collection results |
| Authentication | Verification of identity |
| Authorization | Evaluation of permitted operations |
| Idempotency | Repeated execution having the same intended effect |
| ETag | HTTP representation validator |
| Concurrency control | Prevention or detection of conflicting modifications |
| API versioning | Management of interface contract changes |

The essential design principle is that resource identification, HTTP operation semantics, request validation, response status, and persistence must work together while retaining clearly separated responsibilities. 
