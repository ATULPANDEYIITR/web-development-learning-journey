# REST API Design: Resources, CRUD, HTTP Methods, Status Codes, Pagination, Filtering, and Sorting

## 1. REST API Architecture

Representational State Transfer (REST) is an architectural style for designing network-based applications. A REST API exposes resources through identifiable URLs and allows clients to interact with those resources using HTTP.

A resource represents a domain object or collection of objects. Examples include products, customers, orders, employees, and transactions.

The API separates resource identification from resource representation.

- Resource identification: `/api/v1/products/15`
- Resource representation: JSON containing the product's properties.
- HTTP method: Specifies the requested operation.
- HTTP status code: Communicates the outcome.
- Request headers: Carry metadata such as content type and authentication information.
- Query parameters: Control collection retrieval, filtering, sorting, and pagination.

### 1.1 Resource-oriented architecture

The implementations use a product-management domain.

The principal resource is `Product`.

A product contains:

| Property | Type | Purpose |
|---|---|---|
| id | Integer | Unique resource identifier |
| name | String | Product name |
| category | String | Product classification |
| price | Decimal | Product price |
| stock | Integer | Available inventory |
| created_at | Timestamp | Resource creation time |
| updated_at | Timestamp | Last modification time |
| version | Integer | Resource revision identifier |

A collection endpoint represents multiple products, while an individual endpoint identifies one product.

| Endpoint | Resource |
|---|---|
| `/api/v1/products` | Product collection |
| `/api/v1/products/1` | Individual product |
| `/api/v1/products/25` | Another individual product |

The collection and individual resource endpoints support different operations.

### 1.2 Request-response lifecycle

The application follows this processing sequence:

Client
→ HTTP Request
→ Endpoint Routing
→ Method Validation
→ Request Parsing
→ Input Validation
→ Resource Repository
→ Business Operation
→ HTTP Response
→ Client

Each stage has a separate responsibility.

1. Routing identifies the requested resource.
2. Method validation checks whether the operation is supported.
3. Parsing converts the request representation into structured data.
4. Validation checks property types, required fields, and business constraints.
5. The repository performs resource operations.
6. The response communicates the result through an HTTP status code and optional representation.

Separating these responsibilities makes the API easier to test and maintain.

## 2. Resource Identification and URI Design

A URI identifies a resource independently of the operation performed on it.

For example:

`/api/v1/products/10`

identifies product 10. The HTTP method determines what the client wants to do with that resource.

Resource-oriented URLs use nouns rather than operation names.

Preferred:

- `/products`
- `/products/10`
- `/customers/25`
- `/orders/100`

Avoid action-oriented endpoint designs such as:

- `/getProducts`
- `/createProduct`
- `/deleteProduct/10`

HTTP methods already express the operation.

### 2.1 Collection and individual resources

A collection endpoint supports operations across a group of resources.

`GET /api/v1/products`

An individual endpoint identifies one resource.

`GET /api/v1/products/10`

The distinction is important because collection creation and individual resource modification have different semantics.

### 2.2 API versioning

The implementations use:

`/api/v1/products`

Versioning provides a way to introduce incompatible interface changes without unexpectedly breaking existing clients.

A version change should be considered when the resource representation or API contract changes incompatibly.

The version number does not necessarily represent the internal software release number.

## 3. CRUD Operations

CRUD represents four fundamental data operations:

- Create
- Read
- Update
- Delete

REST commonly maps these operations to HTTP methods.

| CRUD operation | HTTP method | Endpoint |
|---|---|---|
| Create | POST | `/api/v1/products` |
| Read collection | GET | `/api/v1/products` |
| Read individual resource | GET | `/api/v1/products/10` |
| Replace resource | PUT | `/api/v1/products/10` |
| Partially modify resource | PATCH | `/api/v1/products/10` |
| Delete resource | DELETE | `/api/v1/products/10` |

### 3.1 Create: POST

POST creates a resource within a collection.

Example request representation:

`{"name":"Laptop","category":"Electronics","price":75000,"stock":10}`

The server:

1. Parses the JSON representation.
2. Validates required properties.
3. Checks business constraints.
4. Generates a resource identifier.
5. Stores the resource.
6. Returns the created representation.

A successful creation normally returns:

`201 Created`

The response can include a `Location` header identifying the newly created resource.

POST is generally not idempotent. Repeating a creation request can create multiple resources unless the application implements an idempotency mechanism.

### 3.2 Read: GET

GET retrieves a resource without modifying its state.

Collection retrieval:

`GET /api/v1/products`

Individual retrieval:

`GET /api/v1/products/10`

Successful retrieval normally returns:

`200 OK`

GET is safe and idempotent according to HTTP semantics.

A missing resource normally returns:

`404 Not Found`

GET responses can be cached when the resource's caching policy permits it.

### 3.3 Replace: PUT

PUT requests replacement of the target resource representation.

Example:

`PUT /api/v1/products/10`

The client supplies the complete required representation.

If a product contains four mandatory properties, a replacement request must provide all four.

The implementation validates the complete representation before updating the stored resource.

PUT is idempotent when repeated requests establish the same intended resource state.

A significant distinction exists between PUT and PATCH:

- PUT represents complete replacement.
- PATCH represents partial modification.

An API must document whether PUT creates a missing resource or only replaces an existing one.

The supplied implementations use replacement of an existing resource.

### 3.4 Partial modification: PATCH

PATCH modifies selected properties without requiring the complete resource representation.

Example:

`PATCH /api/v1/products/10`

Request:

`{"price":72000,"stock":8}`

Properties not supplied remain unchanged.

The Python, JavaScript, C++, Java, and PostgreSQL implementations model partial updates through field-level changes.

The SQL implementation accepts JSONB input and rejects unsupported properties.

PATCH is not automatically idempotent. Its idempotency depends on the patch operation being applied.

For example, setting a price to 1000 is naturally idempotent, while incrementing a stock value is not.

### 3.5 Delete: DELETE

DELETE requests removal of a resource.

Example:

`DELETE /api/v1/products/10`

A successful deletion commonly returns:

`204 No Content`

The implementations distinguish resource absence from successful deletion.

Deleting a nonexistent resource returns `404 Not Found`.

The PostgreSQL implementation uses soft deletion, changing the resource state to `DELETED` rather than physically removing the record.

This preserves historical information and allows audit records to remain associated with the resource.

## 4. HTTP Method Semantics

HTTP methods are not interchangeable.

| Method | Safe | Idempotent | Primary purpose |
|---|---|---|---|
| GET | Yes | Yes | Retrieve resources |
| POST | No | Generally no | Create or process resources |
| PUT | No | Yes | Replace resource representation |
| PATCH | No | Not necessarily | Partially modify a resource |
| DELETE | No | Yes | Remove resource association |

### 4.1 Safe methods

A safe method is intended to retrieve information without requesting a change to server state.

GET is the principal safe method used in this project.

A GET request must not perform hidden business operations such as deleting inventory or changing account balances.

### 4.2 Idempotency

An operation is idempotent when repeating the same request produces the same intended effect on server state.

For example:

- Setting a product price to 5000 through PUT does not repeatedly increase the price.
- Repeating a DELETE request does not repeatedly remove additional resources.
- Repeating a POST request can create multiple resources.

Idempotency is important when network failures cause clients to retry requests.

### 4.3 Conditional requests

Conditional requests protect resources against unintended concurrent updates.

The PostgreSQL implementation uses a resource `version` field.

A client first retrieves the resource and its version. The client then supplies the expected version during modification.

Conceptually:

1. Client reads version 3.
2. Another client updates the resource to version 4.
3. The first client submits an update expecting version 3.
4. The server rejects the stale modification.

HTTP APIs can implement equivalent protection through ETags and the `If-Match` header.

A failed conditional request normally returns `412 Precondition Failed`.

The SQL implementation uses a version comparison and raises a conflict when the expected version is stale.

## 5. HTTP Status Codes

HTTP status codes communicate the result of processing a request.

They are divided into five broad categories.

| Category | Range | Meaning |
|---|---|---|
| Informational | 100–199 | Request processing information |
| Successful | 200–299 | Request successfully processed |
| Redirection | 300–399 | Additional action or redirection |
| Client error | 400–499 | Client request cannot be processed |
| Server error | 500–599 | Server failed to process a valid request |

### 5.1 Important success codes

| Code | Name | Application |
|---|---|---|
| 200 | OK | Successful retrieval or update |
| 201 | Created | Resource creation |
| 202 | Accepted | Asynchronous processing accepted |
| 204 | No Content | Successful operation without response body |

A successful DELETE request can return 204 when the server has no additional representation to provide.

### 5.2 Important client-error codes

| Code | Name | Application |
|---|---|---|
| 400 | Bad Request | Malformed JSON or invalid parameters |
| 401 | Unauthorized | Missing or invalid authentication |
| 403 | Forbidden | Insufficient authorization |
| 404 | Not Found | Resource does not exist |
| 405 | Method Not Allowed | Unsupported method for the endpoint |
| 409 | Conflict | Resource-state conflict |
| 412 | Precondition Failed | Failed conditional request |
| 415 | Unsupported Media Type | Unsupported request content type |
| 422 | Unprocessable Content | Valid syntax but invalid business data |
| 429 | Too Many Requests | Rate limit exceeded |

The distinction between 401 and 403 is important.

401 concerns authentication. The server cannot establish an acceptable authenticated identity.

403 concerns authorization. The identity is known, but the requested operation is not permitted.

### 5.3 Important server-error codes

| Code | Name | Application |
|---|---|---|
| 500 | Internal Server Error | Unexpected server failure |
| 502 | Bad Gateway | Invalid upstream response |
| 503 | Service Unavailable | Temporary service unavailability |
| 504 | Gateway Timeout | Upstream request timeout |

Internal exception details should not be exposed to external clients.

The implementations return controlled error messages and retain debugging information in server-side logs.

## 6. Request and Response Representations

JSON is used as the principal resource representation.

Example product representation:

| Property | Example |
|---|---|
| id | 1 |
| name | Laptop Pro |
| category | Electronics |
| price | 85000.00 |
| stock | 12 |

A JSON request should declare:

`Content-Type: application/json`

A JSON response should declare:

`Content-Type: application/json`

The request and response representations form part of the API contract.

A resource representation should use consistent property names, types, and meanings.

### 6.1 Request validation

Validation occurs before data is stored.

The implementations enforce:

- Non-empty product names.
- Maximum product-name length.
- Non-empty categories.
- Non-negative prices.
- Non-negative stock values.
- Valid numeric representations.
- Supported resource properties.
- Complete PUT representations.
- Non-empty PATCH representations.

Validation prevents invalid data from entering the resource repository.

### 6.2 Error representation

A structured error response is preferable to an unstructured error string.

Example:

`{"error":{"status":422,"message":"Invalid product price."}}`

A consistent error structure helps clients distinguish validation failures from missing resources and unexpected server failures.

## 7. Pagination

Pagination divides a large collection into smaller response sets.

Without pagination, retrieving thousands or millions of records in a single response can consume substantial memory, processing time, and network bandwidth.

The implementations use page-based pagination.

### 7.1 Page and limit

Two parameters control the result:

- `page`: Requested page number.
- `limit`: Maximum records returned per page.

Example:

`GET /api/v1/products?page=2&limit=10`

The offset calculation is:

\[
\text{offset}=(\text{page}-1)\times\text{limit}
\]

For page 2 and a limit of 10:

\[
\text{offset}=10
\]

The server skips the first ten matching records and retrieves the next ten.

### 7.2 Pagination response

A collection response includes the requested data and pagination metadata.

| Property | Meaning |
|---|---|
| page | Current page |
| limit | Maximum records per page |
| total | Total matching records |
| totalPages | Number of available pages |
| hasNext | Whether another page exists |
| hasPrevious | Whether an earlier page exists |

The number of pages is:

\[
\text{totalPages}
=
\left\lceil
\frac{\text{total}}{\text{limit}}
\right\rceil
\]

The implementations restrict the page limit to a maximum of 100 records.

### 7.3 Offset-pagination limitations

Offset pagination is straightforward and supports direct page navigation.

It has two important limitations:

1. Large offsets can require substantial database scanning.
2. Concurrent insertions and deletions can shift records between pages.

For large, frequently changing datasets, cursor-based pagination can provide more predictable traversal.

A cursor can contain the last observed ordering key, such as `(price, product_id)`.

The next request retrieves records after that key rather than skipping an increasing number of rows.

### 7.4 Stable pagination

A deterministic ordering is necessary for reliable page boundaries.

Sorting only by price can produce ambiguous ordering when multiple products have the same price.

The implementations use product identifiers as secondary ordering keys.

This establishes a deterministic ordering for records with equal primary sort values.

## 8. Filtering

Filtering restricts collection results according to resource properties.

Example:

`GET /api/v1/products?category=Electronics`

The response contains only products belonging to the Electronics category.

### 8.1 Price filtering

The implementations support:

- `min_price`
- `max_price`

Example:

`GET /api/v1/products?min_price=1000&max_price=50000`

The filtering condition is:

\[
\text{minPrice}\leq\text{price}\leq\text{maxPrice}
\]

The API rejects negative price boundaries and minimum values greater than maximum values.

### 8.2 Combined filtering

Multiple filters can be applied together.

Example:

`GET /api/v1/products?category=Electronics&min_price=1000&max_price=50000`

The server applies the conditions before pagination.

This is important because pagination must operate on the filtered result set, not the original unfiltered collection.

The PostgreSQL implementation performs filtering in SQL rather than retrieving the complete table into application memory.

## 9. Sorting

Sorting determines the order in which collection records are returned.

The API supports:

- `id`
- `name`
- `category`
- `price`
- `stock`

The `sort_by` parameter selects the property.

The `order` parameter selects the direction.

Example ascending order:

`GET /api/v1/products?sort_by=price&order=asc`

Example descending order:

`GET /api/v1/products?sort_by=price&order=desc`

### 9.1 Sorting rules

Ascending order places smaller values before larger values.

Descending order reverses that ordering.

String properties use lexical ordering.

Numeric properties use numeric ordering.

A secondary identifier ensures deterministic ordering when two records have identical primary sort values.

### 9.2 Sorting security

Sorting properties must be selected from an explicit allowlist.

The client must not be permitted to supply arbitrary database column names or SQL expressions.

The PostgreSQL implementation uses predefined sorting expressions instead of directly inserting client-supplied strings into SQL statements.

This prevents sorting parameters from becoming SQL injection vectors.

## 10. CRUD, Filtering, Sorting, and Pagination Workflow

The complete collection workflow is:

Client request
→ Validate query parameters
→ Retrieve active resources
→ Apply category filter
→ Apply price filters
→ Determine matching record count
→ Apply deterministic sorting
→ Calculate pagination offset
→ Retrieve requested records
→ Return data and metadata

The order of operations matters.

Filtering before pagination ensures that the total count and returned records refer to the same result set.

Sorting before pagination ensures that pages follow a predictable sequence.

## 11. Python Implementation

The Python file uses the standard library to construct an executable HTTP API.

### 11.1 Architecture

The implementation contains four principal components.

| Component | Responsibility |
|---|---|
| Product | Resource representation |
| ProductRepository | Resource storage and operations |
| ProductAPI | Endpoint and method processing |
| RESTRequestHandler | HTTP request and response handling |

`ProductRepository` uses a dictionary indexed by resource identifier.

A reentrant lock protects operations that modify or retrieve shared repository state.

The repository supports:

- Resource creation.
- Individual retrieval.
- Complete replacement.
- Partial modification.
- Deletion.
- Filtering.
- Sorting.
- Pagination.

### 11.2 HTTP server

The server uses `ThreadingHTTPServer`.

It supports GET, POST, PUT, PATCH, and DELETE.

The request handler parses URL query parameters and JSON request bodies.

It restricts request bodies to 1 MB and validates the content type.

The server binds to the loopback interface by default.

### 11.3 Error handling

The `APIError` exception carries an HTTP status code, message, and optional details.

This separates application-level failures from unexpected internal errors.

Automated tests verify resource creation, retrieval, modification, deletion, validation, and pagination.

## 12. JavaScript Implementation

The JavaScript implementation uses Node.js built-in modules.

Its architecture emphasizes event-driven request processing.

### 12.1 Component design

| Component | Responsibility |
|---|---|
| ProductStore | Resource storage |
| Router | Endpoint matching |
| RESTApplication | Request processing |
| APIError | Controlled error representation |

The resource store uses a private `Map`.

JavaScript private class fields restrict direct access to internal storage.

Product objects are frozen after creation or modification to prevent accidental mutation.

### 12.2 Asynchronous request handling

Node.js processes incoming requests through its event-driven HTTP server.

Request bodies are received in chunks.

The implementation collects these chunks while enforcing a maximum request size.

Promises coordinate asynchronous request-body processing.

This avoids blocking the event loop while waiting for the complete request body.

### 12.3 Routing and policy validation

The router matches the HTTP method and URL pattern.

It distinguishes:

- Unknown resources.
- Unsupported methods.
- Valid resource operations.

The sorting implementation uses an allowlist, and the error handler returns a structured problem response.

Request identifiers help associate client-visible errors with server-side logs.

## 13. C++17 Implementation

The C++ implementation emphasizes explicit domain modeling and controlled state transitions.

### 13.1 Main structures

| Structure | Responsibility |
|---|---|
| Product | Product resource |
| ProductInput | Validated input representation |
| QueryOptions | Collection query parameters |
| PageResult | Paginated response |
| HTTPResponse | Response metadata and content |

The `ProductRepository` uses `std::map` to store resources by identifier.

The implementation uses:

- Enumerations for HTTP methods and status codes.
- Structures for domain data.
- Exceptions for controlled failures.
- STL algorithms for filtering and sorting.
- Optional values for missing filters.
- JSON escaping for string serialization.

### 13.2 Domain separation

The repository performs data operations independently of the API demonstration.

This makes it possible to test resource behavior without requiring an HTTP server.

The example is an application-level REST model, not a complete network-facing HTTP implementation.

### 13.3 Complexity

For \(n\) stored products:

| Operation | Typical complexity |
|---|---|
| Map-based lookup | \(O(\log n)\) |
| Map insertion | \(O(\log n)\) |
| Map deletion | \(O(\log n)\) |
| Filtering | \(O(n)\) |
| Sorting | \(O(n\log n)\) |
| Pagination extraction | \(O(k)\) after sorting, where \(k\) is page size |

The implementation favors explicit resource behavior and predictable data structures over external framework dependencies.

## 14. Java 17 Implementation

The Java implementation models an enterprise-oriented resource service.

### 14.1 Domain model

Java records represent immutable data structures.

The main records are:

- `Product`
- `ProductInput`
- `Pagination`
- `ProductPage`

The `ProductRepository` manages the product collection.

`ApiException` represents controlled API failures.

The implementation uses Java collections, streams, comparators, and concurrent maps.

### 14.2 Concurrent resource operations

`ConcurrentHashMap` provides thread-safe individual map operations.

`compute()` is used for atomic resource modifications.

`AtomicLong` generates resource identifiers.

These mechanisms reduce race conditions in individual operations.

They do not provide a complete transaction system across multiple independent resources.

A production service would normally use database transactions and persistent storage.

### 14.3 HTTP processing

The Java server uses the JDK's built-in `HttpServer`.

The endpoint handles collection and individual resource operations.

The implementation includes:

- HTTP method dispatch.
- Query parsing.
- JSON parsing for supported scalar properties.
- Input validation.
- Response serialization.
- HTTP status mapping.
- Request body size restrictions.

The included JSON parser is intentionally limited to the scalar product representation. A production service should use a maintained JSON parser with comprehensive JSON and schema support.

## 15. PostgreSQL Implementation

The PostgreSQL implementation models a persistent resource-management system.

It goes beyond basic CRUD by adding database-level integrity, resource versioning, audit history, and reporting.

### 15.1 Relational schema

The principal tables are:

| Table | Purpose |
|---|---|
| api_users | API identities and roles |
| products | Persistent product resources |
| product_audit | Resource modification history |
| api_request_logs | HTTP request records |
| http_status_reference | HTTP status definitions |

The `products` table uses a generated primary key.

Check constraints enforce valid prices, stock values, and resource versions.

### 15.2 Resource states

The `resource_state` enumeration defines:

- ACTIVE
- ARCHIVED
- DELETED

Only active resources appear in the `active_products` view.

This separates resource availability from physical row existence.

### 15.3 Database functions

The SQL implementation includes dedicated functions for:

- `create_product`
- `get_product`
- `replace_product`
- `patch_product`
- `delete_product`
- `search_products`
- `can_perform_operation`

These functions represent database operations corresponding to the API's resource semantics.

### 15.4 Triggers

The metadata trigger updates:

- `updated_at`
- `version`
- `deleted_at`

The audit trigger records insertions, updates, and physical deletions.

The audit record stores previous and new resource representations as JSONB.

This provides a historical record of database-level resource changes.

### 15.5 Concurrency control

The resource version acts as an optimistic concurrency token.

An update succeeds only when the supplied expected version matches the current resource version.

If the versions differ, the operation raises a conflict.

This prevents a client from silently overwriting a newer resource representation.

### 15.6 Database indexes

The database defines indexes for common access patterns:

- Active resource retrieval.
- Category filtering.
- Price filtering.
- Name sorting.
- Recent resource updates.
- Audit history.
- API request reporting.

Indexes improve retrieval performance for appropriate query patterns, but they consume storage and increase write costs.

Query plans should be inspected using `EXPLAIN`.

## 16. HTTP Authorization and Security

Resource operations must be protected against unauthorized access.

Authentication establishes the identity of the caller.

Authorization determines whether that identity can perform a particular operation.

The SQL implementation defines three roles:

| Role | GET | POST | PUT | PATCH | DELETE |
|---|---|---|---|---|---|
| ADMIN | Yes | Yes | Yes | Yes | Yes |
| EDITOR | Yes | Yes | Yes | Yes | Yes |
| VIEWER | Yes | No | No | No | No |

The `can_perform_operation` function evaluates the role-based policy.

The example demonstrates authorization rules, not a complete authentication system. An actual HTTP deployment must securely authenticate callers and pass a trusted identity to the authorization layer.

### 16.1 Input security

Important controls include:

- Strict property allowlists.
- Request body size restrictions.
- Numeric range validation.
- Safe JSON parsing.
- SQL parameterization.
- Restricted sorting fields.
- Controlled error messages.
- Resource-level authorization.
- Rate limiting.
- Request logging.

### 16.2 SQL injection prevention

Client-supplied filter values should be bound as SQL parameters.

Dynamic sorting should use predefined expressions rather than arbitrary client-supplied SQL.

The PostgreSQL implementation uses this approach in its search function.

### 16.3 Data exposure

An API should return only the properties required by its contract.

Internal database fields, authentication secrets, private operational metadata, and sensitive audit details should not be exposed through ordinary resource representations.

## 17. HTTP Method and Resource Behavior Comparison

| Requirement | POST | GET | PUT | PATCH | DELETE |
|---|---|---|---|---|---|
| Create resource | Primary | No | Contract-dependent | No | No |
| Retrieve resource | No | Primary | No | No | No |
| Full replacement | No | No | Primary | No | No |
| Partial modification | No | No | No | Primary | No |
| Remove resource | No | No | No | No | Primary |
| Safe | No | Yes | No | No | No |
| Idempotent | Generally no | Yes | Yes | Depends | Yes |

The API contract must clearly document the semantics of each supported method.

## 18. Performance Considerations

Performance depends on collection size, query complexity, storage architecture, and network behavior.

Important considerations include:

- Limit the number of records returned per request.
- Avoid unnecessary database queries.
- Index frequently filtered columns.
- Use deterministic sorting.
- Prefer cursor pagination for very large collections.
- Restrict request-body sizes.
- Avoid loading entire database tables into application memory.
- Monitor response latency.
- Use connection pooling for database access.
- Apply rate limits to protect service capacity.

The Python, JavaScript, C++, and Java implementations use in-memory resource storage for executable demonstrations.

Their data disappears when the process terminates.

The PostgreSQL implementation provides persistent relational storage.

## 19. Testing and Failure Scenarios

The source files include executable tests or demonstrations of the main resource operations.

Important test scenarios include:

| Scenario | Expected behavior |
|---|---|
| Create valid product | 201 Created |
| Retrieve existing product | 200 OK |
| Retrieve missing product | 404 Not Found |
| Replace valid product | 200 OK |
| Submit incomplete PUT | 422 Unprocessable Content |
| Submit partial PATCH | 200 OK |
| Submit empty PATCH | 400 Bad Request |
| Delete existing product | 204 No Content |
| Use unsupported HTTP method | 405 Method Not Allowed |
| Submit malformed JSON | 400 Bad Request |
| Submit negative price | 422 Unprocessable Content |
| Submit unsupported sort field | 400 Bad Request |
| Request invalid page | 400 Bad Request |
| Supply stale resource version | Conflict response |

Testing should also cover concurrent updates, duplicate requests, authentication failures, authorization failures, large collections, and database transaction rollback.

## 20. Limitations of the Demonstration

The implementations are designed to demonstrate REST resource behavior rather than provide a complete production deployment.

The principal limitations are:

1. Python, JavaScript, C++, and Java examples use in-memory storage.
2. The C++ program models API responses but does not implement an HTTP network server.
3. The Java JSON parser supports only the scalar properties required by the demonstration.
4. The JavaScript implementation does not provide persistent storage.
5. The Python server does not implement authentication.
6. The SQL permission function is not automatically connected to an authenticated HTTP identity.
7. The PostgreSQL soft-delete model requires an explicit retention and archival policy.
8. Cursor pagination is discussed but not implemented.
9. Distributed caching and rate limiting are outside the implementation.
10. Production deployment requires TLS, secure authentication, authorization enforcement, monitoring, backup, and operational controls.

These limitations distinguish a technically executable learning implementation from a fully managed production API platform.

## 21. Practical API Design Decisions

| Design decision | Reason |
|---|---|
| Noun-based resource URLs | Clear resource identification |
| Versioned API paths | Controlled interface evolution |
| JSON representations | Structured request and response exchange |
| POST for collection creation | Standard resource creation semantics |
| PUT for replacement | Complete representation semantics |
| PATCH for partial changes | Avoids unnecessary property replacement |
| DELETE for removal | Consistent resource deletion semantics |
| Explicit status codes | Predictable client behavior |
| Bounded pagination | Controls response size |
| Filtering before pagination | Correct matching-record totals |
| Allowlisted sorting | Prevents arbitrary query construction |
| Secondary sort key | Deterministic pagination |
| Resource versioning | Prevents stale updates |
| Database constraints | Protects persistent data integrity |
| Audit triggers | Records resource modification history |

## 22. Complete Resource Processing Model

The implementations demonstrate the relationship between resource identity, HTTP semantics, validation, persistence, and response generation.

The complete conceptual model is:

Resource Definition
→ URI Identification
→ HTTP Method Selection
→ Request Parsing
→ Authentication
→ Authorization
→ Input Validation
→ Resource Operation
→ Database or Repository Processing
→ HTTP Status Determination
→ Response Representation
→ Audit and Monitoring

For collection operations, filtering, sorting, and pagination are applied as part of resource retrieval.

For modification operations, resource validation and concurrency controls protect the stored state.

REST API design therefore requires more than assigning HTTP methods to database operations. It requires a consistent resource model, well-defined request and response contracts, correct HTTP semantics, controlled errors, predictable collection retrieval, and enforceable data-integrity rules.
