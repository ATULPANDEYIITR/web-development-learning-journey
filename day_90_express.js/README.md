# Express.js: Server, Routes, Middleware, Controllers and Error Handling

## 1. Architecture Overview

Express.js is a lightweight web framework for Node.js used to build HTTP servers, REST APIs and web applications.

It provides an application interface for registering routes, composing middleware, processing HTTP requests and generating responses.

An Express application follows a request-processing architecture:

    HTTP Client
         |
         v
    Express Application
         |
         v
    Application Middleware
         |
         v
    Router
         |
         v
    Route Middleware
         |
         v
    Controller
         |
         v
    Service Layer
         |
         v
    Repository / Database
         |
         v
    HTTP Response

Errors follow a separate processing path:

    Middleware / Route / Controller
                 |
                 v
             next(error)
                 |
                 v
        Error-handling middleware
                 |
                 v
            HTTP Response

The five implementations demonstrate this architecture through Python simulation, a functional Express.js application, a C++ request-processing engine, a Java enterprise model and a PostgreSQL relational design.

## 2. Express Server

An Express server is a Node.js HTTP application that receives client requests and sends HTTP responses.

The central application object is created using `express()`.

The application supports:

- HTTP method registration.
- Middleware registration.
- Route configuration.
- Request and response processing.
- Router mounting.
- Error-handling middleware.
- Server lifecycle management.

### Application initialization

The JavaScript implementation initializes an Express application and configures JSON parsing.

The JSON parser converts valid JSON request bodies into JavaScript objects accessible through `req.body`.

Request-size restrictions help prevent unnecessarily large payloads from consuming application resources.

The `disable("x-powered-by")` configuration removes an unnecessary framework-identification response header.

### Server lifecycle

The application listens on a configurable TCP port.

A production server should also consider:

- Graceful shutdown.
- Connection draining.
- Startup validation.
- Environment-specific configuration.
- Logging.
- Health checks.
- Database connection management.
- Reverse-proxy configuration.

The JavaScript implementation includes startup, shutdown and signal handling.

## 3. HTTP Request and Response Objects

Express provides two central objects during request processing.

| Object | Responsibility |
|---|---|
| `req` | Represents the incoming HTTP request |
| `res` | Controls the outgoing HTTP response |
| `next` | Transfers execution to the next middleware or error handler |

### Request object

Important request properties include:

| Property | Purpose |
|---|---|
| `req.method` | HTTP method |
| `req.path` | URL pathname |
| `req.originalUrl` | Original request URL |
| `req.params` | Route parameters |
| `req.query` | Query-string parameters |
| `req.body` | Parsed request body |
| `req.headers` | Request headers |
| `req.ip` | Client address according to proxy configuration |

For example, a request to `/api/users/15` can produce a route parameter:

- Parameter name: `id`
- Parameter value: `15`

Query parameters are different. A request to `/api/users?page=2` produces a query parameter named `page`.

Request parameters identify values embedded in route paths. Query parameters usually control filtering, searching, sorting or pagination.

### Response object

Common response methods include:

| Method | Purpose |
|---|---|
| `res.status()` | Sets the HTTP status |
| `res.json()` | Sends a JSON response |
| `res.send()` | Sends a response body |
| `res.set()` | Sets response headers |
| `res.redirect()` | Redirects a client |
| `res.end()` | Completes the response |

A successful resource-creation operation normally returns HTTP 201.

A successful retrieval normally returns HTTP 200.

The application should return appropriate HTTP status codes instead of reporting every operation as successful.

## 4. Middleware

Middleware is a function that participates in processing an HTTP request.

An Express middleware function generally receives:

- `req`: incoming request.
- `res`: outgoing response.
- `next`: callback for transferring control.

A typical middleware function performs an operation and then calls `next()`.

Middleware can also terminate the request by sending a response.

### Middleware execution

Express executes middleware according to registration and mounting order.

For example:

    app.use(requestIdMiddleware);
    app.use(securityMiddleware);
    app.use(loggingMiddleware);
    app.use(rateLimiter);

The request passes through these components before reaching the relevant route.

The order matters. Authentication must execute before a protected controller performs its operation.

### Middleware categories

| Category | Responsibility |
|---|---|
| Application-level | Applies across an application |
| Router-level | Applies to a particular router |
| Route-level | Applies to selected routes |
| Built-in | Provided by Express |
| Third-party | Supplied by external packages |
| Error-handling | Processes errors |

### Application-level middleware

Application-level middleware is registered using `app.use()` or an HTTP-specific application method.

Typical applications include:

- Request identification.
- Logging.
- Security headers.
- Request parsing.
- Rate limiting.
- Authentication.

### Router-level middleware

Router-level middleware is registered on an Express Router.

It allows an application to organize related routes and their shared processing requirements.

For example, administrator routes can share an authentication middleware without applying the same restriction to public routes.

### Route-level middleware

Route-level middleware applies to a particular route.

An identifier-validation middleware can validate a user ID before the controller retrieves the corresponding record.

This separates input validation from business operations.

### Built-in middleware

Express includes middleware such as:

- `express.json()`
- `express.urlencoded()`
- `express.static()`

These components handle common request-processing requirements.

Third-party middleware should be evaluated for maintenance, security, performance and compatibility before being included in an application.

### Middleware execution and next()

The `next()` function transfers control to the next applicable processing component.

There are important distinctions:

- `next()` continues normal middleware execution.
- `next(error)` transfers control to error-handling middleware.
- `next('route')` skips the remaining callbacks for the current route and proceeds to subsequent matching routes.
- Sending a response terminates the normal response lifecycle.

Calling `next()` multiple times or sending multiple responses can produce incorrect application behavior.

## 5. Routing

Routing determines how an application responds to a particular HTTP method and URL.

Express provides methods corresponding to HTTP operations.

| Method | Typical operation |
|---|---|
| GET | Retrieve a resource |
| POST | Create a resource |
| PUT | Replace a resource |
| PATCH | Partially update a resource |
| DELETE | Remove a resource |

### Route definitions

A route definition associates an HTTP method and URL pattern with one or more processing functions.

Examples of route patterns include:

- `/api/users`
- `/api/users/:id`
- `/api/products/:productId`
- `/api/orders/:orderId/items`

Route parameters are available through `req.params`.

### Router objects

An Express Router is a modular routing system.

It allows routes to be separated from the main application file.

A typical project organization is:

    src/
      app.js
      server.js
      routes/
        userRoutes.js
        adminRoutes.js
      controllers/
        userController.js
        adminController.js
      services/
        userService.js
      repositories/
        userRepository.js
      middleware/
        authentication.js
        validation.js
        errorHandler.js
      errors/
        AppError.js

The main application mounts a router using `app.use()`.

For example, mounting a user router at `/api/users` makes its relative routes accessible beneath that path.

### Route matching

Express matches requests against registered routes.

Route registration order matters when route patterns overlap.

More specific routes should be considered before broad parameterized routes when their patterns could otherwise overlap.

A missing route eventually reaches the application's 404 handling logic.

## 6. Controllers

A controller handles the application-level processing associated with a matched route.

It receives request information, coordinates the relevant service operation and produces an HTTP response.

The JavaScript implementation uses a `UserController` class.

Its operations include:

- Creating a user.
- Retrieving a user.
- Listing users.
- Deleting a user.

### Controller responsibilities

A controller should:

- Read the necessary request data.
- Apply request-level validation.
- Call the relevant service.
- Select an appropriate HTTP status.
- Format the response.
- Forward unexpected errors to the error-handling system.

Business rules should not be unnecessarily concentrated inside route definitions.

### Controller and service distinction

A controller is concerned with HTTP interaction.

A service is concerned with application and business operations.

For example:

    HTTP Request
         |
         v
    User Route
         |
         v
    User Controller
         |
         v
    User Service
         |
         v
    User Repository
         |
         v
    Database

This separation makes testing and maintenance easier.

The Python, C++ and Java implementations also demonstrate separate controller and repository responsibilities.

## 7. Service and Repository Layers

The service layer contains application operations that may involve validation, business rules and coordination between different resources.

The repository layer manages data access.

In the JavaScript example, `UserRepository` uses a `Map` for demonstration purposes.

The repository supports:

- Record creation.
- Record retrieval.
- Collection retrieval.
- Record deletion.
- Duplicate-email detection.

The `UserService` validates data before invoking repository operations.

A production implementation would normally replace the in-memory repository with a persistent database.

A relational repository should use parameterized SQL queries, connection pooling and transaction management.

In-memory collections do not provide persistence across server restarts and do not guarantee consistency across multiple application instances.

## 8. Request Validation

Validation determines whether incoming request data satisfies application requirements.

The example user API applies the following rules:

| Field | Validation |
|---|---|
| Name | Required string |
| Name length | Maximum 100 characters |
| Email | Required string |
| Email length | Maximum 254 characters |
| Email format | Basic email-format validation |
| User ID | Positive safe integer |

Validation should occur before data reaches sensitive business operations.

A distinction exists between validation and sanitization.

- Validation determines whether input is acceptable.
- Sanitization transforms or normalizes input when appropriate.

For example, trimming surrounding whitespace and normalizing an email address are normalization operations.

Validation does not replace parameterized database queries, output encoding or authorization checks.

## 9. Error Handling

Error handling provides a consistent mechanism for responding to failed requests.

Express supports centralized error-handling middleware.

An error-handling middleware function has four parameters:

`(err, req, res, next)`

The four-parameter signature distinguishes it from ordinary middleware.

### Error categories

| HTTP status | Meaning | Example |
|---|---|---|
| 400 | Bad Request | Invalid input |
| 401 | Unauthorized | Missing authentication |
| 403 | Forbidden | Insufficient permission |
| 404 | Not Found | Missing resource |
| 409 | Conflict | Duplicate email |
| 429 | Too Many Requests | Rate limit exceeded |
| 500 | Internal Server Error | Unexpected application failure |
| 503 | Service Unavailable | Required service unavailable |

### Operational and unexpected errors

Operational errors represent expected application failures.

Examples include:

- Invalid request parameters.
- Missing resources.
- Duplicate records.
- Failed authentication.
- Rate-limit violations.

Unexpected errors represent failures that should not expose implementation details to clients.

The example application uses a custom `AppError` class for expected failures.

Unexpected failures receive a generic HTTP 500 response.

Detailed error information should be recorded in protected server logs.

### Express 5 asynchronous errors

Express 5 automatically forwards rejected promises and exceptions from asynchronous route handlers to error-handling middleware.

This makes asynchronous controller implementations simpler.

For Express 4, asynchronous handlers generally require explicit error forwarding or a wrapper.

### Response completion

An error handler should check `res.headersSent`.

If response headers have already been sent, the handler should delegate the error to Express's default error handler.

A completed HTTP response cannot safely be replaced with another response.

## 10. Authentication and Security Middleware

Authentication establishes the identity or credentials of a requesting client.

Authorization determines whether that identity has permission to perform a particular operation.

These are separate security decisions.

The example includes administrator authentication through a bearer token.

The token is read from an environment variable rather than embedded as a production secret in source code.

The demonstration uses constant-time token comparison.

This is not a complete authentication system. A production implementation also needs token issuance, expiration, revocation, authorization policies and secure credential management.

### Security controls

| Control | Purpose |
|---|---|
| Authentication | Verifies credentials |
| Authorization | Enforces permissions |
| Rate limiting | Limits excessive requests |
| Request-size limits | Restricts resource consumption |
| Security headers | Reduces selected browser security risks |
| Input validation | Rejects malformed data |
| Parameterized SQL | Prevents SQL injection |
| HTTPS | Protects data in transit |
| Structured logging | Supports monitoring and investigation |

Applications operating behind reverse proxies must configure trusted proxy behavior carefully.

Incorrect proxy trust settings can affect client-IP identification, secure-cookie behavior and rate limiting.

## 11. HTTP Status and Response Design

Consistent response structures simplify client-side integration.

The implementations use a response structure containing:

- Success indicator.
- Data or error information.
- HTTP status.
- Request correlation identifier where applicable.

Example response structure:

    {
      "success": true,
      "data": {
        "id": 1,
        "name": "Atul Pandey",
        "email": "atul@example.com"
      }
    }

An error response should provide a stable error code and a meaningful message without exposing internal stack traces.

Request identifiers allow application logs to be correlated across different processing components.

## 12. Python Implementation

The Python implementation simulates Express-style request processing without external dependencies.

It uses standard-library features to represent application architecture.

| Component | Implementation |
|---|---|
| Request | Dataclass |
| Response | Dataclass |
| HTTP methods | Enum |
| Middleware | Callable functions |
| Router | Route registry and regular expressions |
| Controller | UserController |
| Repository | UserRepository |
| Errors | Custom exception classes |
| Application | Middleware execution pipeline |

### Middleware composition

The application uses recursive middleware composition.

Each middleware receives a continuation function that executes the next component.

This reproduces the important control-flow behavior of Express middleware.

### Routing

The router stores HTTP methods, compiled path patterns, parameter names and controller functions.

Route parameters are extracted from matching URL segments.

### Testing

The test harness verifies:

- Successful resource creation.
- User retrieval.
- User listing.
- Invalid input.
- Missing resources.
- Authentication failures.
- Authorized administrator access.
- Successful deletion.
- Repeated deletion.

The implementation demonstrates architecture and behavior rather than providing a production HTTP server.

## 13. JavaScript Implementation

The JavaScript implementation is the actual Express 5 application.

It uses Node.js and the Express package.

Its architecture is organized into the following components:

| Component | Responsibility |
|---|---|
| Express application | HTTP server configuration |
| UserRepository | In-memory data management |
| UserService | Business operations and validation |
| UserController | HTTP response management |
| User Router | User endpoint registration |
| Admin Router | Administrator endpoints |
| Request middleware | Request identification and logging |
| Security middleware | Response security headers |
| Rate limiter | Request-frequency control |
| Error middleware | Centralized exception handling |

The implementation uses asynchronous methods in its repository and service layers.

Express 5 handles rejected promises returned by route handlers.

The rate limiter uses a `Map` to maintain request counters and expiration timestamps.

Its in-memory implementation is suitable for demonstration but not for coordinated rate limiting across multiple server instances.

A distributed deployment requires shared rate-limit state, such as a Redis-backed implementation.

## 14. C++17 Implementation

The C++ implementation provides a lower-level request-processing engine.

It models the main architectural components without depending on Express or external libraries.

Its domain model includes:

- HTTP methods.
- Request states.
- Request objects.
- Response objects.
- Custom exceptions.
- Route definitions.
- Middleware functions.
- Repository operations.
- Controllers.
- Application dispatch.

### Router implementation

The router divides paths into segments.

Static segments are compared directly.

Parameterized segments are stored in the request parameter collection.

This makes route matching explicit and demonstrates the internal responsibilities normally handled by a framework.

### Middleware implementation

C++ functions and callable objects represent middleware.

A continuation function passes control to the next middleware component.

The application catches operational and unexpected exceptions separately.

### Performance considerations

The route registry uses a vector, making route lookup linear in the number of registered routes.

The repository uses an ordered map, providing logarithmic lookup.

These choices make the implementation easy to inspect.

Large routing systems may benefit from indexed route registries or trie-based matching.

## 15. Java 17 Enterprise Implementation

The Java implementation emphasizes domain modeling, encapsulation and service separation.

It uses Java 17 records for immutable domain and response objects.

Its architecture separates:

- HTTP domain types.
- Request context.
- Middleware contracts.
- Middleware implementations.
- Repository interfaces.
- Repository implementations.
- Services.
- Controllers.
- Router.
- Application composition.

### Interface-based design

The `UserRepository` interface separates data-access contracts from the in-memory implementation.

This allows the repository to be replaced with a database-backed implementation without changing controller responsibilities.

### Middleware composition

The `Middleware` interface defines a common processing contract.

Each middleware receives a request and a continuation.

The application executes the middleware sequence before routing the request.

### Concurrency

The example uses `ConcurrentHashMap` and `AtomicInteger`.

These structures support concurrent access to individual repository operations.

The complete create operation is not transactional. Duplicate-email detection and insertion must be made atomic in a production implementation, typically through a database unique constraint and transaction.

### Enterprise considerations

A production Java service would generally require:

- Persistent repository implementations.
- Transaction boundaries.
- Authentication integration.
- Authorization policies.
- Structured observability.
- Request validation.
- Connection pooling.
- Configuration management.

## 16. PostgreSQL Database Architecture

The SQL implementation models the operational configuration and execution history of an Express-style API.

It separates API configuration from runtime request records.

### Relational model

    Applications
        |
        +---- Controllers
        |
        +---- API Routes
        |        |
        |        +---- Route Middleware
        |        |
        |        +---- Request Logs
        |                    |
        |                    +---- Response Logs
        |                    |
        |                    +---- Error Logs
        |
        +---- Middleware Registry
        |
        +---- Authentication Policies
        |
        +---- Rate Limit Policies

### Database tables

| Table | Purpose |
|---|---|
| `applications` | Stores application configuration |
| `controllers` | Registers controller modules |
| `api_routes` | Defines HTTP endpoints |
| `middleware_registry` | Registers middleware components |
| `route_middleware` | Associates middleware with routes |
| `request_logs` | Records request execution |
| `response_logs` | Records HTTP responses |
| `error_logs` | Stores application errors |
| `authentication_policies` | Stores authentication configuration |
| `rate_limit_policies` | Stores request-frequency policies |

### Constraints and integrity

Primary keys uniquely identify records.

Foreign keys maintain relationships between applications, routes, controllers, middleware and request records.

Unique constraints prevent duplicate route definitions and duplicate configuration names.

Check constraints validate fields such as HTTP status codes, request durations and policy limits.

### Triggers

The request-state trigger prevents completed or failed requests from returning to another state.

It also calculates request duration when a completion timestamp is provided.

The response-validation trigger ensures that response records are created only after request processing has reached a terminal state.

### Functions and procedures

The `create_request` function verifies application and route eligibility before recording a new processing request.

The `complete_request` procedure records the final request state and corresponding HTTP response.

The procedure performs the state update, response insertion and internal-error recording within the calling transaction.

### Reporting

The database includes reporting mechanisms for:

- Application request volume.
- Request completion and failure counts.
- Average execution duration.
- Error categories.
- Route authentication requirements.
- Middleware coverage.
- Route configuration eligibility.

Indexes support common filtering and reporting operations.

The SQL database records application configuration and request execution history. It does not execute Express middleware or replace the Node.js application.

## 17. Important Architectural Distinctions

| Concept | Primary responsibility | Typical implementation |
|---|---|---|
| Express server | Receives HTTP traffic | `app.listen()` |
| Application | Configures the server | `express()` |
| Middleware | Processes requests | `app.use()` |
| Router | Organizes endpoint matching | `express.Router()` |
| Route | Associates method and path with handlers | `router.get()` |
| Controller | Handles HTTP-level operations | Controller function |
| Service | Executes application rules | Service class |
| Repository | Manages persistent data | Database repository |
| Error handler | Processes failures | Four-argument middleware |

These components are related but are not interchangeable.

A route identifies how a request is dispatched.

Middleware provides reusable request-processing behavior.

A controller handles the selected operation.

A service implements business rules.

A repository manages data access.

Error-handling middleware provides a centralized failure-processing mechanism.

## 18. Failure Scenarios and Edge Cases

| Failure | Expected handling |
|---|---|
| Unsupported HTTP method | Reject or return 404/405 according to application routing policy |
| Unknown endpoint | 404 response |
| Invalid JSON | Body-parser error response |
| Missing required field | 400 response |
| Invalid resource identifier | 400 response |
| Missing record | 404 response |
| Duplicate email | 409 response |
| Missing credentials | 401 response |
| Insufficient permissions | 403 response |
| Excessive requests | 429 response |
| Unexpected exception | 500 response |
| Database unavailable | Service failure response, usually 503 or 500 depending on the failure |

A robust application should also account for:

- Database timeouts.
- Duplicate concurrent requests.
- Partial transactions.
- Malformed headers.
- Large payloads.
- Unhandled promise rejections.
- Slow downstream services.
- Client disconnects.
- Requests arriving during shutdown.

## 19. Performance and Production Considerations

### Routing performance

The number and complexity of registered routes influence dispatch behavior.

Avoid unnecessarily broad route patterns.

### Middleware overhead

Every middleware component adds processing work.

Global middleware should be limited to operations genuinely required across the application.

### Database access

Production systems should use connection pooling and indexed queries.

Repeated full-table scans can become expensive as data volume grows.

### Logging

Structured logging makes requests easier to trace.

Sensitive information such as passwords, bearer tokens, session identifiers and confidential request bodies should not be logged.

### Rate limiting

In-memory rate limiting is process-local.

Multiple application instances require a shared state mechanism when consistent limits are required.

### Graceful shutdown

The server should stop accepting new connections and allow existing requests to complete within a controlled shutdown period.

### Error exposure

Production error responses should not expose stack traces, SQL statements, internal paths or secret configuration values.

### Testing

An Express application should include:

- Unit tests for services.
- Controller tests.
- Middleware tests.
- Router tests.
- API integration tests.
- Database integration tests.
- Authentication tests.
- Failure-path tests.

## 20. Implementation Comparison

| Area | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Request model | Dataclass | Express request | Struct | Domain class | Request table |
| Middleware | Callable chain | Express middleware | Function chain | Middleware interface | Registry |
| Routing | Regex router | Express Router | Segment matching | Route registry | Route definitions |
| Controllers | Class | Class | Class | Class | Controller registry |
| Validation | Exceptions | Service validation | Custom exceptions | Validation exceptions | Constraints |
| Error handling | Application handler | Express error middleware | Exception handler | Application handler | Error records |
| Persistence | In-memory | Map | Ordered map | Concurrent map | Relational tables |
| Testing | Assertions | API tests | Test harness | Integration harness | SQL queries |

The JavaScript implementation is the framework-based application. The other source files demonstrate its request-processing concepts through different programming and database models.

## 21. Practical Learning Outcomes

The implementations establish the relationships between HTTP request processing, middleware composition, route matching, controller execution, service operations and error propagation.

The central architectural principle is separation of responsibilities:

- The server manages HTTP communication.
- Middleware performs reusable request-processing tasks.
- Routers organize endpoint dispatch.
- Controllers manage HTTP-level operations.
- Services enforce application rules.
- Repositories manage data.
- Error handlers provide consistent failure responses.
- PostgreSQL maintains persistent configuration and operational records.

This architecture provides a maintainable foundation for REST APIs and larger Node.js backend applications.
