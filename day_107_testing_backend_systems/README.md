# Testing Backend Systems

## 1. Project Overview

This project demonstrates a structured approach to testing backend systems through four essential testing categories:

1. Unit testing
2. Integration testing
3. API testing
4. Database testing

The project implements the same user-management functionality independently in Python, JavaScript, C++17, Java 17, and PostgreSQL.

The application supports:

- Creating users.
- Retrieving users by ID.
- Deleting users.
- Validating names and email addresses.
- Preventing duplicate email addresses.
- Testing database constraints.
- Validating API response statuses.
- Testing complete application workflows.

The objective is to demonstrate how different testing levels identify defects in backend applications.

## 2. Problem Definition

Backend applications contain multiple components that interact with one another.

A typical backend system includes:

- Business logic.
- Service classes.
- Data repositories.
- Database connections.
- API endpoints.
- Request validation.
- Error handling.

A defect in one component can affect other components.

For example, a user-registration endpoint might return a successful response even when the database rejects the record.

Testing each component independently is not sufficient to guarantee that the entire application works correctly.

A structured testing strategy is required to verify individual functions, component interactions, external interfaces, and database operations.

## 3. Testing Architecture

The project follows a layered architecture.

    Client
       |
       v
    API Layer
       |
       v
    Application Service
       |
       v
    Repository Layer
       |
       v
    Database

Each layer has a corresponding testing responsibility.

### Unit Testing

Unit testing verifies individual functions or methods independently.

Examples:

- User creation.
- Email validation.
- Name validation.
- Duplicate email detection.
- User deletion.

Unit tests isolate business logic from external dependencies.

### Integration Testing

Integration testing verifies interactions between multiple application components.

Examples:

- Creating a user and retrieving the same user.
- Creating a user and deleting the record.
- Verifying that application services produce consistent results.

Integration tests identify communication and data-consistency problems.

### API Testing

API testing verifies the behavior of application endpoints.

The project demonstrates the following API contracts:

| Operation | Method | Expected status |
|---|---|---|
| Create user | POST | 201 |
| Retrieve user | GET | 200 |
| Missing user | GET | 404 |
| Invalid input | POST | 400 |
| Missing route | GET | 404 |

The API tests validate:

- HTTP status codes.
- Request payloads.
- Response structures.
- Input validation.
- Error handling.

### Database Testing

Database testing verifies persistence and data integrity.

The project tests:

- Record insertion.
- Record retrieval.
- Record counting.
- Unique email constraints.
- Parameterized queries.
- Database validation.

The Python and JavaScript implementations use SQLite in-memory databases.

The Java implementation uses JDBC with SQLite.

The C++ implementation provides an in-memory repository simulation rather than a real database connection.

The PostgreSQL implementation uses actual PostgreSQL tables, constraints, and PL/pgSQL functions.

## 4. Implementation Details

### Python

Technology:

- Python 3.
- unittest.
- sqlite3.
- http.server.
- urllib.

The Python implementation uses the built-in unittest framework.

Each testing category is organized into a separate test class.

An SQLite in-memory database provides isolated database testing.

The API tests start a local HTTP server on an automatically allocated port.

No external Python packages are required.

Execution:

    python backend_testing.py

### JavaScript

Technology:

- Node.js 18 or newer.
- node:assert.
- node:http.
- node:sqlite.
- Fetch API.

The JavaScript implementation uses Node.js native modules.

The database repository uses prepared statements.

The HTTP server supports user creation and retrieval.

The asynchronous API tests use fetch and validate actual HTTP responses.

Execution:

    node backend_testing.js

Note: Node.js must provide the built-in node:sqlite module. Use a supported Node.js release with that module enabled.

### C++17

Technology:

- C++17.
- STL containers.
- Exceptions.
- Function objects.

The C++ implementation provides a lightweight testing framework.

It uses unordered_map for efficient user lookup and email indexing.

The API component simulates API contracts through response objects.

The repository is an in-memory database simulation, not a PostgreSQL or SQLite driver.

Compilation:

    g++ -std=c++17 -O2 -Wall -Wextra backend_testing.cpp -o backend_testing

Execution:

    ./backend_testing

On Windows:

    backend_testing.exe

### Java 17

Technology:

- Java 17.
- JDBC.
- SQLite JDBC driver.
- HttpServer.
- HttpClient.

The Java implementation uses records for immutable user objects.

The repository uses prepared statements and JDBC resource management.

The HTTP server implements POST and GET operations.

The API tests use Java's built-in HTTP client.

The SQLite JDBC driver must be available on the classpath.

Compile:

    javac -cp ".;sqlite-jdbc.jar" BackendTesting.java

Run on Windows:

    java -cp ".;sqlite-jdbc.jar" BackendTesting

On Linux or macOS, replace the classpath separator with a colon:

    javac -cp ".:sqlite-jdbc.jar" BackendTesting.java

    java -cp ".:sqlite-jdbc.jar" BackendTesting

### PostgreSQL

Technology:

- PostgreSQL 14 or newer.
- SQL.
- PL/pgSQL.
- JSONB.
- Database constraints.

The SQL implementation creates a dedicated schema named backend_testing.

It implements:

- User creation functions.
- User retrieval functions.
- User deletion functions.
- API response simulations.
- Database integrity constraints.
- Automated SQL test execution.
- Test result reporting.

Execute:

    createdb testing_db

    psql -U postgres -d testing_db -f backend_testing.sql

The script records test outcomes in a temporary table and prints a summary.

The API functions simulate response contracts within PostgreSQL. They do not create an externally accessible HTTP server.

## 5. Test Case Design

The following test scenarios are included.

| Category | Test scenario | Expected result |
|---|---|---|
| Unit | Valid user creation | Success |
| Unit | Empty user name | Rejected |
| Unit | Invalid email | Rejected |
| Unit | Duplicate email | Rejected |
| Unit | Email normalization | Lowercase |
| Unit | User deletion | Success |
| Integration | Create and retrieve | Matching data |
| Integration | Create and delete | Record removed |
| API | POST user | HTTP 201 |
| API | GET existing user | HTTP 200 |
| API | GET missing user | HTTP 404 |
| API | Invalid request | HTTP 400 |
| Database | Insert record | Success |
| Database | Retrieve record | Correct data |
| Database | Duplicate email | Constraint violation |
| Database | Count records | Correct count |

## 6. Validation and Error Handling

Input validation is performed before creating user records.

The implementations enforce:

- Non-empty names.
- Valid email formats.
- Normalized email addresses.
- Unique email addresses.
- Positive user identifiers.
- Valid request structures where supported.
- Bounded API request bodies.

Database queries use parameterized statements in the SQLite implementations.

The PostgreSQL implementation uses function parameters and database constraints.

Error handling distinguishes between invalid input, missing records, duplicate records, and unexpected failures.

API error responses use appropriate HTTP status codes.

## 7. Security Considerations

Backend testing should include security-related checks as part of a broader testing strategy.

Important considerations include:

**SQL injection prevention**

Use prepared statements and parameterized SQL queries rather than dynamically concatenating user input.

**Input validation**

Validate data types, lengths, formats, and required fields.

**Request size restrictions**

Limit incoming request bodies to prevent excessively large payloads.

**Error disclosure**

Avoid returning database credentials, stack traces, internal paths, or sensitive implementation details in production API responses.

**Data isolation**

Use temporary databases or isolated schemas for automated testing.

**Resource management**

Close database connections, HTTP servers, and other resources after test execution.

**Test data management**

Use synthetic records rather than real customer information.

The demonstration API servers are intended for local testing. They do not implement production authentication, authorization, TLS, rate limiting, or comprehensive JSON parsing.

## 8. Performance and Complexity Analysis

Let:

- n represent the number of stored users.
- k represent the number of test cases.

### User operations

| Operation | Hash-based implementation | SQL implementation |
|---|---|---|
| Create user | O(n) duplicate scan | O(log n) indexed lookup and insertion, approximately |
| Retrieve user | O(1) average | O(log n) indexed lookup, approximately |
| Delete user | O(1) average | O(log n) indexed lookup and deletion, approximately |
| Count records | O(n) or maintained count | O(n) in general |

The application service implementations scan existing users for duplicate email detection.

The repository implementations enforce uniqueness through a hash index or database constraint.

Database performance depends on indexing, query plans, transaction overhead, and storage configuration.

### Testing complexity

If each test performs a bounded number of operations, the total test execution cost is approximately:

O(k)

For tests that scan all n records, the corresponding cost is O(n) per test.

Memory consumption depends on the number of test records and the data structures used.

## 9. Important Technical Considerations

### Test Isolation

Each test should operate on independent data.

The examples create fresh service objects and in-memory databases for most test cases.

Production testing environments should also isolate transactions and external dependencies.

### Deterministic Testing

Tests should produce predictable results.

Avoid relying on:

- External network availability.
- Production database records.
- Current timestamps.
- Random test data without controlled seeds.
- Shared mutable test environments.

### Test Coverage

Passing test cases do not automatically establish complete application correctness.

Additional test coverage should include:

- Boundary values.
- Concurrent user creation.
- Database transaction rollback.
- Connection failures.
- API authentication.
- Authorization failures.
- Request timeouts.
- Invalid JSON.
- Large payloads.
- Database migrations.
- Recovery after application failures.

### Concurrency Testing

Concurrent requests can expose race conditions.

For example, two requests may attempt to register the same email address simultaneously.

A database unique constraint provides an important final protection against duplicate records.

Concurrency tests should verify transaction isolation and correct handling of constraint violations.

### Continuous Integration

These tests can be integrated into a CI pipeline.

A typical workflow is:

1. Install required dependencies.
2. Compile or prepare the application.
3. Initialize the test database.
4. Run unit tests.
5. Run integration tests.
6. Run API tests.
7. Run database tests.
8. Collect test results.
9. Fail the pipeline when a test fails.

## 10. Expected Outcomes

A successful execution should demonstrate:

- Correct application-level validation.
- Consistent service behavior.
- Successful database operations.
- Enforcement of database constraints.
- Correct API status codes.
- Successful integration between application components.
- Automated reporting of test outcomes.

Each language implementation is independent and can be executed without relying on the other implementations.

The project provides a foundation for expanding backend testing into larger applications using frameworks such as pytest, Jest, JUnit, GoogleTest, Testcontainers, and dedicated API testing tools.
