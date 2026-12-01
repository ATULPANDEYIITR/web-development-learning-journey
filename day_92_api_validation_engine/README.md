# API Validation: Request Validation, Schemas, Sanitization and Error Responses

## 1. Technical Scope

API validation is the process of determining whether incoming requests satisfy the structural, semantic, security and business rules of an application.

An API receives data from clients that may be incomplete, incorrectly typed, malformed, inconsistent or intentionally malicious. Validation establishes whether the application can safely process the submitted information.

This implementation models an enterprise user-registration API across Python, JavaScript, C++17, Java 17 and PostgreSQL.

The principal processing pipeline is:

Request received
→ Request size and media-type checks
→ JSON parsing
→ Schema identification
→ Field validation
→ Type validation
→ Sanitization
→ Cross-field validation
→ Business-rule validation
→ Database constraints
→ Persistence
→ Structured response

The implementations distinguish four important mechanisms:

| Mechanism | Purpose |
|---|---|
| Request validation | Determines whether submitted data satisfies defined rules |
| Schema validation | Defines the permitted structure and constraints |
| Sanitization | Normalizes or transforms permitted input |
| Error handling | Communicates validation and processing failures through structured responses |

These mechanisms are related but are not interchangeable.

## 2. Request Validation

Request validation examines the actual data submitted by an API client.

A user-registration request contains:

| Field | Data type | Requirement | Constraint |
|---|---|---|---|
| username | String | Required | 3–30 characters |
| email | String | Required | Valid email structure, maximum 254 characters |
| age | Integer | Required | 18–120 |
| role | String | Required | user, editor or admin |
| website | String | Optional | HTTPS URL |
| bio | String | Optional | Maximum 500 characters |

Validation considers several independent properties.

### Structural validation

Structural validation determines whether the request has the expected representation.

A request body must be a JSON object rather than a string, array or null value.

An application must distinguish between:

- A field that is absent.
- A field explicitly containing null.
- A field containing an empty string.
- A field containing a value of the wrong type.

These conditions can have different meanings in an API contract.

### Type validation

Type validation checks whether the actual value matches the declared field type.

For example:

- `age: 33` is an integer.
- `age: "33"` is a string.
- `age: true` is a Boolean.

Python requires special attention because Boolean is a subclass of integer. The Python implementation explicitly prevents Boolean values from satisfying integer validation.

JavaScript distinguishes arrays from ordinary objects and uses explicit runtime type checks.

C++17 uses `std::variant` to represent supported JSON-like value types.

Java 17 uses explicit domain types and runtime type checking.

PostgreSQL uses JSONB type inspection and relational column constraints.

### Semantic validation

A value can have the correct data type but still be invalid.

For example, an integer age of 15 satisfies the integer type requirement but violates the minimum-age constraint.

Similarly, a string can have an acceptable length but fail an email-format or username-format requirement.

Semantic validation therefore evaluates the meaning and permitted range of a value.

## 3. Schema Validation

A schema is a formal description of the structure and permitted values of a request.

The schema acts as a contract between an API provider and its clients.

It defines:

- Field names.
- Data types.
- Required and optional fields.
- Nullability.
- Minimum and maximum values.
- String-length restrictions.
- Regular-expression constraints.
- Enumerated values.
- Sanitization policies.
- Unknown-field handling.

### Required and optional fields

A required field must be present.

An optional field can be omitted without causing validation failure.

Optionality does not automatically mean that null is permitted. Nullability is a separate schema property.

### Enumerated values

The role field permits exactly three values:

- user
- editor
- admin

Values such as superuser, administrator and root are rejected.

This prevents clients from introducing arbitrary role values through an ordinary registration endpoint.

### Unknown-field rejection

The implementations reject fields that do not belong to the declared schema.

For example, a client might submit:

`{"username":"atul_dev","isAdmin":true}`

The `isAdmin` field is not part of the registration contract.

Rejecting undeclared fields helps prevent mass-assignment vulnerabilities, where applications accidentally allow clients to modify internal or privileged properties.

An alternative API design can ignore unknown fields, but that behavior must be explicitly defined and consistently implemented.

### Schema versioning

The PostgreSQL model associates each schema with a version number.

Versioning allows an API to maintain distinct contracts as its requirements evolve.

A production schema registry should preserve the historical definition used to validate each request. Modifying an existing version without preserving its previous definition can make historical audit results unreliable.

## 4. Sanitization

Sanitization transforms accepted input into a consistent representation or removes specifically prohibited content.

The implementations demonstrate:

| Sanitization operation | Mechanism |
|---|---|
| Username normalization | Trimming and lowercase conversion |
| Email normalization | Trimming and case normalization |
| Text normalization | Unicode NFKC normalization where supported |
| Control-character handling | Removal of selected control characters |
| URL validation | Restriction to HTTPS URLs |
| Plain-text restriction | Rejection of HTML-like markup |

### Validation versus sanitization

Validation determines whether a value is acceptable.

Sanitization modifies a value according to a defined policy.

For example:

`" Atul_Dev "` can be normalized to `"atul_dev"`.

The original value has unnecessary surrounding whitespace and mixed capitalization. The normalized value follows the application's username convention.

Sanitization should not silently change the meaning of user input.

### Sanitization is not universal security protection

Removing HTML tags does not make arbitrary text safe for every output context.

Security controls must match the destination:

- SQL queries require parameterized statements.
- HTML output requires context-aware HTML encoding.
- JavaScript output requires JavaScript-context encoding.
- URLs require scheme and destination validation.
- File paths require path-boundary restrictions.
- Shell commands should avoid direct interpolation of user input.

The implementations do not treat input sanitization as a replacement for output encoding, authorization or database security.

## 5. Error Responses

An API must communicate failures in a consistent and machine-readable format.

The implementations use structured errors containing:

- An application error code.
- A human-readable message.
- The affected field where applicable.
- A collection of validation details.

Example response structure:

`{"success":false,"error":{"code":"VALIDATION_FAILED","message":"Request validation failed.","details":[{"field":"age","code":"OUT_OF_RANGE","message":"Value is below minimum."}]}}`

### HTTP status distinctions

| HTTP status | Meaning | Example |
|---|---|---|
| 201 | Created | Valid registration successfully persisted |
| 400 | Bad Request | Malformed JSON or invalid request representation |
| 409 | Conflict | Duplicate email address |
| 413 | Content Too Large | Request exceeds the permitted body size |
| 415 | Unsupported Media Type | Unsupported content type |
| 422 | Unprocessable Content | Valid JSON with invalid field values |
| 500 | Internal Server Error | Unexpected application failure |

A distinction between malformed syntax and semantically invalid data improves API consistency.

A malformed JSON document cannot be processed as a valid request object. A correctly formed JSON object with an age of 15 can be parsed but fails the application's business constraints.

### Error aggregation

The validation engines collect multiple field errors during a validation operation.

For example, an invalid registration request can produce errors for username, email, age and role rather than forcing the client to correct one field per request.

This reduces unnecessary client-server interactions.

Some failures, such as malformed JSON or an unsupported media type, are request-level failures and are handled before field-level validation.

### Error information and security

Error responses should explain how clients can correct their requests without disclosing:

- Database credentials.
- Internal file paths.
- SQL statements.
- Authentication tokens.
- Stack traces.
- Internal service topology.

Detailed diagnostics belong in appropriately restricted operational logs.

## 6. Cross-Field Validation

Field-level validation examines individual values.

Cross-field validation evaluates relationships between multiple values.

The implementations demonstrate password confirmation.

Two individually valid strings do not necessarily constitute a valid registration pair.

The business rule requires:

`password == confirmPassword`

The password must also contain at least 12 characters.

Cross-field validation is useful for:

- Password confirmation.
- Start and end dates.
- Minimum and maximum transaction limits.
- Billing and shipping information.
- Conditional mandatory fields.
- Mutually exclusive options.

These rules belong at the application or domain-validation layer rather than being represented exclusively as independent field constraints.

## 7. Python Implementation

**File:** `api_validation.py`

The Python implementation models validation as a configurable schema-driven engine.

### Main components

| Component | Responsibility |
|---|---|
| FieldSchema | Defines individual field constraints |
| RequestSchema | Groups fields into a request contract |
| Sanitizer | Normalizes permitted string values |
| APIValidator | Performs field and schema validation |
| ValidationIssue | Represents a structured validation failure |
| ValidationResult | Stores validated data and errors |
| RequestProcessor | Manages the request-processing pipeline |
| APIResponse | Constructs HTTP-oriented response representations |

### Implementation decisions

Dataclasses represent schema definitions and validation results.

Enums define stable error codes and request states.

Dictionaries represent JSON-like objects.

Lists collect multiple validation failures.

Sets can support membership-based checks.

The validation engine separates type verification from sanitization and constraint evaluation.

This makes it possible to add new field definitions without rewriting the complete request processor.

The implementation also includes explicit JSON parsing errors, a 16 KB request limit, logging and executable assertions.

### Important edge case

Python considers Boolean values to be integers under its type hierarchy.

The implementation checks the exact integer type to prevent `True` from passing an age validation rule.

### Execution

Run:

`python api_validation.py`

The script executes its tests before demonstrating valid and rejected requests.

## 8. JavaScript Implementation

**File:** `api-validation.js`

The JavaScript implementation emphasizes event-driven processing, asynchronous operations and policy evaluation.

### Main components

| Component | Responsibility |
|---|---|
| APIError | Represents HTTP-oriented application errors |
| Sanitizer | Normalizes input |
| SchemaRegistry | Stores request schemas |
| ValidationEngine | Evaluates field constraints |
| UserRepository | Simulates asynchronous persistence |
| APIService | Coordinates the request lifecycle |
| EventEmitter | Publishes accepted and rejected request events |

### Event-driven processing

The service emits two events:

- `request.accepted`
- `request.rejected`

These events separate request processing from operational monitoring.

An enterprise application can use a similar mechanism for metrics, audit events and monitoring integrations.

### Asynchronous operations

The repository exposes asynchronous email lookup and persistence operations.

The registration process checks whether an email already exists before creating a user.

The example demonstrates application-level duplicate detection. A production database must also enforce a unique constraint because concurrent requests can otherwise pass an initial lookup simultaneously.

### Security decisions

The JavaScript implementation:

- Limits request body size.
- Checks the content type.
- Rejects malformed JSON.
- Rejects unknown fields.
- Uses an allowlist for roles.
- Rejects URLs containing embedded credentials.
- Uses generated request identifiers.
- Avoids exposing unexpected internal exceptions.

### Execution

Run:

`node api-validation.js`

The tests cover successful registration, validation failures, duplicate registration, malformed JSON, unsupported content types and oversized requests.

## 9. C++17 Implementation

**File:** `api_validation.cpp`

The C++ implementation emphasizes explicit type representation, deterministic validation and domain-oriented processing.

### Main components

| Component | Responsibility |
|---|---|
| Value | Represents supported request value types |
| FieldSchema | Defines validation constraints |
| RequestSchema | Represents the request contract |
| Sanitizer | Performs controlled normalization |
| ValidationEngine | Evaluates request data |
| RequestPolicy | Evaluates email uniqueness |
| ResponseFormatter | Produces structured diagnostic output |

### Type representation

The `std::variant` type represents:

- Null.
- Boolean.
- Number.
- String.

The request itself is represented using an ordered map.

This provides explicit type handling without requiring an external JSON library.

The program accepts an already-decoded request model rather than implementing a complete JSON parser.

### Complexity considerations

Let:

- F represent the number of schema fields.
- R represent the number of request properties.
- L represent the length of an individual string.

With ordered maps, schema and request lookups are generally logarithmic.

The primary validation process is approximately:

`O(R log F + F log R + L)`

Regular-expression processing depends on the expression and input length.

The example uses standard-library regular expressions for controlled validation patterns.

### Execution

Compile:

`g++ -std=c++17 -O2 -Wall -Wextra -pedantic api_validation.cpp -o api_validation`

Run:

`./api_validation`

The program runs executable assertions and prints accepted and rejected requests.

## 10. Java 17 Implementation

**File:** `ApiValidation.java`

The Java implementation models API validation as an enterprise service with explicit domain types, policy objects and controlled state transitions.

### Main components

| Component | Responsibility |
|---|---|
| FieldSchema | Immutable field definition |
| RequestSchema | Immutable request contract |
| ValidationIssue | Structured error information |
| ValidationResult | Immutable validation outcome |
| SanitizationPolicy | Defines input normalization behavior |
| TypeValidator | Verifies runtime data types |
| ValidationService | Evaluates request constraints |
| RequestLifecycle | Enforces valid processing transitions |
| UserRepository | Provides synchronized persistence |
| APIService | Coordinates registration operations |

### Records and immutable structures

Java records represent field definitions, users, validation issues and API responses.

Immutable collections prevent accidental modification of schema definitions after registration.

This makes the schema contract more predictable during concurrent request processing.

### Request lifecycle

The Java implementation uses the following states:

`RECEIVED → VALIDATING → VALIDATED → PERSISTED`

A failed validation follows:

`RECEIVED → VALIDATING → REJECTED`

Invalid transitions raise an exception.

This prevents the application from persisting a request that has not completed validation.

### Enterprise considerations

The repository uses synchronized operations to demonstrate serialized email uniqueness checks within a single process.

A real multi-instance enterprise application should enforce uniqueness through database constraints and transactional operations.

The service also generates a unique request identifier and maps domain failures to HTTP-oriented responses.

### Execution

Compile:

`javac ApiValidation.java`

Run:

`java ApiValidation`

The program tests valid registration, rejected requests, duplicate emails, incorrect types and lifecycle transitions.

## 11. PostgreSQL Implementation

**File:** `api_validation.sql`

The PostgreSQL implementation models API validation as a persistent relational workflow.

### Database entities

| Table | Purpose |
|---|---|
| request_schemas | Stores request schema definitions and versions |
| schema_fields | Stores field-level validation rules |
| api_requests | Stores incoming request records and processing state |
| validation_errors | Stores field-level failures |
| validation_audit | Records request-state transitions |
| registered_users | Stores successfully registered users |

### Relationship model

`request_schemas`
→ `schema_fields`

`request_schemas`
→ `api_requests`

`api_requests`
→ `validation_errors`

`api_requests`
→ `validation_audit`

`api_requests`
→ `registered_users`

Foreign keys maintain referential integrity between these entities.

Unique constraints prevent duplicate schema definitions, field definitions, usernames, emails and request-to-user registrations.

### JSONB

The `payload` column uses PostgreSQL JSONB.

JSONB supports:

- Structured JSON storage.
- Field extraction.
- JSON type inspection.
- Containment and filtering.
- GIN indexing.

The implementation uses JSONB to retain incoming request data while relational columns enforce important persistence constraints.

### Database constraints

Database constraints provide a final integrity boundary.

Examples include:

- Username format.
- Email format.
- Permitted age range.
- Role allowlists.
- HTTP status ranges.
- Request state consistency.

Application-level validation and database constraints serve different purposes.

Application validation produces detailed client-facing errors. Database constraints protect stored data against invalid writes from any application path.

### Triggers

Two triggers demonstrate database-enforced workflow behavior.

`enforce_request_transition()` prevents invalid request-state transitions.

`audit_request_state()` records changes in the request lifecycle.

The audit mechanism creates a persistent record of state changes without requiring each application operation to write the audit record separately.

### Validation functions

`sanitize_string()` normalizes text.

`is_valid_email()` checks email structure.

`validate_field()` evaluates field-level constraints.

`validate_api_request()` processes an incoming request against its registered schema.

`is_request_persistable()` determines whether a request satisfies the persistence conditions.

### Stored procedure

`persist_validated_user()` transfers successfully validated information into the registered-users table.

It checks the request state and performs insertion within the caller's transaction.

### Indexing

The implementation provides:

- B-tree indexes for request state and chronological retrieval.
- B-tree indexes for request-related error retrieval.
- A GIN index for JSONB payload queries.

These indexes support common operational reporting and request-inspection patterns.

### Transactions and failure handling

The database demonstrates controlled handling of invalid state transitions and uniqueness violations.

The validation and persistence operations should be executed within appropriate transaction boundaries.

A production application should ensure that failed persistence rolls back the associated request-state update rather than leaving partially completed workflow data.

## 12. API Request Lifecycle

The complete workflow can be represented as follows:

`Client`
↓
`HTTP Request`
↓
`Request Size and Content-Type Checks`
↓
`JSON Parsing`
↓
`Schema Identification`
↓
`Structural Validation`
↓
`Field Type Validation`
↓
`Constraint Evaluation`
↓
`Sanitization`
↓
`Cross-Field Validation`
↓
`Business Rule Evaluation`
↓
`Database Constraints`
↓
`Persistence`
↓
`HTTP Response`

The stages serve different purposes.

| Stage | Main responsibility |
|---|---|
| HTTP checks | Verify request-level transport requirements |
| Parsing | Convert the request body into structured data |
| Schema identification | Select the appropriate request contract |
| Structural validation | Check required, optional and unknown fields |
| Type validation | Verify permitted data types |
| Constraint evaluation | Enforce ranges, patterns and allowed values |
| Sanitization | Normalize permitted values |
| Cross-field validation | Evaluate relationships between fields |
| Business rules | Evaluate application-specific conditions |
| Database constraints | Protect persistent data integrity |
| Persistence | Commit accepted information |
| Response generation | Communicate the result |

The exact order of some operations depends on the API contract. For example, normalization may be necessary before evaluating a canonical username or email representation.

## 13. Validation Failure Scenarios

The implementations demonstrate several common failure conditions.

| Scenario | Expected outcome |
|---|---|
| Missing username | Required-field error |
| Username shorter than three characters | Length validation error |
| Invalid email | Format validation error |
| Age below 18 | Range validation error |
| Age represented as a string | Type validation error |
| Boolean submitted as an integer | Type validation error |
| Unsupported role | Enumeration error |
| Unknown privileged property | Unknown-field error |
| Explicit null for a non-nullable field | Nullability error |
| HTML markup in plain-text bio | Sanitization rejection |
| HTTP URL where HTTPS is required | URL validation failure |
| Duplicate email | Conflict response |
| Malformed JSON | Bad Request response |
| Oversized body | Content Too Large response |
| Unsupported media type | Unsupported Media Type response |

These scenarios distinguish parsing failures, schema violations, sanitization failures and persistence conflicts.

## 14. Security and Production Considerations

### Input boundaries

Enforce request-size limits before expensive processing.

Set maximum lengths for strings and limit the complexity and nesting depth of structured input.

### Schema enforcement

Use explicit allowlists for fields, roles and permitted values.

Never assume that a field is safe because the client interface does not expose it.

### Authentication and authorization

Validation does not establish user identity or permissions.

Authentication determines who is making the request.

Authorization determines whether that identity can perform the requested operation.

A syntactically valid request from an unauthorized user must still be rejected.

### Database integrity

Use parameterized SQL statements.

Enforce uniqueness and important invariants in the database.

Use transactions for multi-operation persistence workflows.

### Concurrency

Application-level existence checks are not sufficient for uniqueness.

Two simultaneous requests can both observe an available email address.

A database unique constraint provides the authoritative concurrency-safe guarantee.

### Logging and monitoring

Record:

- Request identifiers.
- Validation outcomes.
- Error categories.
- Processing duration.
- Endpoint information.
- Request-state transitions.

Avoid recording passwords, tokens, authentication secrets or unrestricted sensitive payloads.

### Error consistency

Use stable application error codes.

Keep client-facing messages separate from internal exception details.

Return appropriate HTTP status codes and avoid exposing implementation-specific diagnostics.

### Unicode considerations

String length can have different meanings across programming languages.

Some environments count UTF-8 bytes, others count UTF-16 code units or Unicode code points.

Production APIs should define their length semantics explicitly and test internationalized input.

### Limitations

The implementations deliberately provide different engineering perspectives rather than identical feature sets.

| Implementation | Important limitation |
|---|---|
| Python | Uses standard-library schema definitions rather than a complete external JSON Schema implementation |
| JavaScript | Uses a lightweight custom schema engine and simulated repository |
| C++17 | Uses a decoded request representation rather than a complete JSON parser |
| Java 17 | Uses an in-memory repository and simplified HTTP response model |
| PostgreSQL | Implements a practical flat-field schema model rather than the full JSON Schema specification |

The PostgreSQL example also uses database-specific regular expressions and JSONB operations. Its SQL functions should be extended and tested before being used as a complete production API validation framework.

## 15. Comparative Implementation Architecture

| Engineering concern | Python | JavaScript | C++17 | Java 17 | PostgreSQL |
|---|---|---|---|---|---|
| Schema representation | Dataclasses | Objects and Maps | Structs | Records and classes | Relational tables |
| Type representation | Runtime types | Runtime types | Variant | Domain types | JSONB and SQL types |
| Validation | Schema engine | Validation engine | Validation engine | Validation service | PL/pgSQL |
| Sanitization | Functions | Static policies | Static functions | Policy interface | SQL function |
| Errors | Dataclasses | Custom exceptions | Error structures | Custom exceptions | Error records |
| State management | Result objects | Event-driven service | Domain objects | Lifecycle service | Enum and triggers |
| Persistence | Not implemented | In-memory repository | Policy simulation | In-memory repository | Relational database |
| Testing | Assertions | Executable tests | Executable tests | Executable tests | SQL queries and constraints |

## 16. Important Technical Distinctions

### Validation versus authorization

Validation determines whether the request data conforms to the API contract.

Authorization determines whether the requesting identity is permitted to perform the operation.

A request can pass validation and still fail authorization.

### Validation versus sanitization

Validation evaluates acceptability.

Sanitization normalizes or transforms input.

A normalized value must still satisfy the applicable constraints.

### Schema validation versus database validation

Schema validation checks the submitted request against an application contract.

Database validation protects persistent data and relational integrity.

Both are required in a robust application architecture.

### Client-side versus server-side validation

Client-side validation improves usability by identifying mistakes before submission.

Server-side validation is mandatory because clients can bypass or modify browser-side checks.

The server must independently enforce the API contract.

### Field validation versus business-rule validation

Field validation examines individual properties.

Business-rule validation evaluates relationships, permissions, uniqueness and domain conditions.

A technically valid request does not necessarily represent an acceptable business operation.

## 17. Performance and Reliability

Validation is performed for every incoming request, making its computational cost relevant to API throughput.

Practical optimization decisions include:

- Compile reusable regular expressions once.
- Cache immutable schema definitions.
- Avoid repeated parsing of the same request body.
- Limit payload size and string length.
- Use efficient membership structures for enumerations.
- Avoid unnecessary transformations.
- Index frequently queried database columns.
- Use bounded asynchronous operations for external lookups.
- Enforce uniqueness through database constraints.
- Avoid excessive logging of rejected payloads.

For larger APIs, schema validation can be organized by endpoint, HTTP method and schema version.

Nested objects, arrays, conditional requirements, recursive schemas and external references require a more comprehensive schema-validation implementation than the flat-field models demonstrated here.
