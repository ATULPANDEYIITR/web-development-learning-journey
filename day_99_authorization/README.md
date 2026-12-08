# Authorization: RBAC, Permissions, Protected APIs and Ownership Models

## Domain Scope

Authorization determines which authenticated identities may perform particular operations on protected resources.

This implementation models four related security mechanisms:

| Mechanism | Responsibility |
|---|---|
| Role-Based Access Control (RBAC) | Assigns permissions through organizational roles |
| Permission management | Defines allowed operations on resource types |
| Protected API authorization | Enforces access policies at application endpoints |
| Ownership-based access | Restricts resource operations according to ownership |

Authentication establishes an identity. Authorization evaluates whether that identity can perform a requested operation.

An authenticated user is not automatically authorized to access every resource.

## Authorization Architecture

The domain follows this relationship:

Tenant → Users → Roles → Permissions

Tenant → Resources → Ownership

API Request → Authentication → Authorization Policy → Permission Evaluation → Ownership Verification → Decision → Audit

The implementation combines RBAC with resource ownership and tenant isolation.

### Role-Based Access Control

RBAC associates users with roles and roles with permissions.

For example:

| Role | Permission | Resource |
|---|---|---|
| Reader | Read | Document |
| Editor | Read | Document |
| Editor | Update | Document |
| Administrator | Read | Document |
| Administrator | Create | Document |
| Administrator | Update | Document |
| Administrator | Delete | Document |
| Administrator | Manage users | User |

A user can receive multiple roles. The effective permission set is the union of permissions granted by active assigned roles.

This avoids assigning individual permissions repeatedly to every user.

### Permission Model

A permission consists of two attributes:

- Resource type: the protected object category.
- Action: the operation being requested.

Examples:

- `document:read`
- `document:create`
- `document:update`
- `document:delete`
- `user:manage_users`

A permission represents an operation capability, not unrestricted access to every instance of that resource type.

For example, `document:update` does not automatically authorize modification of another tenant's documents.

### Permission Denials

The implementations support explicit user-level denials.

An explicit denial overrides an otherwise valid role permission.

The evaluation rule is:

1. Check authentication and account status.
2. Reject explicit permission denials.
3. Validate resource availability.
4. Enforce tenant isolation.
5. Check role-derived permissions.
6. Enforce ownership restrictions when required.

This establishes a deterministic decision order.

The model does not implement arbitrary combinations of conditional allow and deny policies. More complex environments may require attribute-based policies, delegated authority, or contextual risk evaluation.

## Resource Ownership Models

Ownership associates a protected resource with an individual user.

A resource contains:

| Attribute | Meaning |
|---|---|
| Resource ID | Unique resource identifier |
| Resource type | Document, record, or another object category |
| Owner ID | User responsible for the resource |
| Tenant ID | Organizational security boundary |
| Active status | Whether the resource remains accessible |
| Version | Modification sequence |

Ownership and RBAC answer different questions.

- RBAC determines whether a user has the required operation permission.
- Ownership determines whether the user satisfies an additional resource-specific restriction.

For an ownership-protected update, both conditions must hold:

`Has document:update permission AND Is resource owner`

An administrator role does not automatically bypass ownership requirements in this implementation.

A production system can define a separate administrative override policy, but such an exception should be explicit, audited, and restricted.

### Tenant Isolation

Tenant isolation prevents users belonging to one organization from accessing resources belonging to another.

A resource's tenant identifier must correspond to its owner's tenant when the resource is registered.

The database enforces this relationship through a composite foreign key.

Tenant isolation remains independent of role permissions. An administrator in one tenant does not gain access to another tenant merely because the administrator has broad permissions.

## Protected API Authorization

Protected API endpoints associate HTTP operations and paths with authorization requirements.

Examples:

| Method | Endpoint | Permission | Ownership |
|---|---|---|---|
| GET | `/api/documents/read` | `document:read` | Not required |
| PUT | `/api/documents/update` | `document:update` | Required |
| POST | `/api/users/manage` | `user:manage_users` | Not required |

The API authorization process is:

1. Identify the registered endpoint.
2. Validate the authenticated identity.
3. Retrieve its authorization policy.
4. Identify the required permission.
5. Validate the requested resource.
6. Enforce tenant isolation.
7. Evaluate role permissions.
8. Check ownership when configured.
9. Return an authorization decision.
10. Record the decision for auditing.

An unregistered endpoint is rejected.

Unknown routes must not inherit an unrestricted default policy.

The examples model authentication as an already established identity. A real API must validate session credentials or cryptographically verified access tokens before passing the identity into the authorization service.

## Python Implementation

The Python implementation models authorization as an in-memory repository security service.

### Domain structures

Dataclasses represent:

- `Permission`
- `Role`
- `User`
- `Resource`
- `APIEndpoint`
- `AuditEvent`

Enums distinguish authorization effects.

Sets represent role assignments and explicit permission denials. Dictionaries provide direct lookup for users, roles, resources, and endpoints.

### AuthorizationEngine

The central service provides:

- Role registration.
- User registration.
- Role assignment and revocation.
- Explicit permission denial.
- Resource registration.
- API endpoint registration.
- Permission evaluation.
- Ownership validation.
- Tenant isolation.
- Resource modification.
- Audit reporting.

The `authorize()` method centralizes authorization decisions.

The `call_api()` method applies endpoint-specific authorization policies.

The `update_resource()` method demonstrates a protected operation requiring both an update permission and resource ownership.

### Failure handling

Custom exceptions distinguish authentication failures, permission denials, missing resources, and invalid configuration.

The test scenarios cover valid reads, unauthorized updates, cross-tenant access, disabled accounts, explicit denials, unknown identities, and missing resources.

The implementation records authorization outcomes in a structured audit list.

Time complexity for role permission evaluation is proportional to the number of assigned roles. Permission membership checks use sets, providing average constant-time lookup.

The in-memory implementation is intended for simulation and learning. It does not provide distributed consistency or persistent audit storage.

## JavaScript Implementation

The JavaScript implementation emphasizes event-driven authorization and asynchronous API processing.

### Event-driven audit

`AuthorizationEventBus` extends Node.js `EventEmitter`.

Every authorization decision publishes a structured event containing:

- Request identifier.
- Timestamp.
- User identifier.
- Resource identifier.
- Permission.
- Decision.
- Reason.

An event listener collects these events for reporting.

This separates authorization evaluation from the audit consumer.

### Collection structures

The implementation uses:

- `Map` for users, roles, resources, and API policies.
- `Set` for role assignments and explicit denials.
- Immutable policy objects for registered endpoints.
- Structured cloning when returning resource data.

The `handleRequest()` method is asynchronous and demonstrates how endpoint authorization can be incorporated into middleware-based request processing.

`updateResource()` performs an authorization check before replacing resource state and incrementing its version.

### Security characteristics

Input validation rejects invalid identifiers and malformed resource payloads.

Explicit denials are evaluated before role permissions.

Resource objects are not returned directly to external callers. Structured copies reduce accidental mutation of internal state.

The example does not implement a production authentication server, distributed event transport, or persistent storage.

For concurrent production deployments, audit events should be delivered to durable storage or a reliable message-processing system.

## C++17 Implementation

The C++ implementation provides a repository-style governance engine using explicit domain structures and standard-library containers.

### Domain representation

The implementation defines:

- `Permission`
- `Role`
- `User`
- `Resource`
- `BranchPolicy`
- `AuditRecord`

`Action` and `Decision` are strongly typed enumerations.

Ordered sets represent permissions and role assignments. Maps provide deterministic identity-based lookup.

### GovernanceEngine

The engine implements registration, assignment, revocation, permission denial, resource creation, authorization, protected updates, and audit reporting.

The `authorize()` method evaluates:

- Identity existence.
- Authentication state.
- Account status.
- Explicit denial.
- Resource availability.
- Tenant consistency.
- Role permissions.
- Ownership requirements.

The method returns an explicit allow or deny decision and records the reason.

### BranchPolicy

The policy object contains three independent restrictions:

- Authentication requirement.
- Tenant isolation.
- Ownership requirement.

This allows different resource operations to use different authorization rules without duplicating the central evaluation engine.

### Performance

The principal data structures have the following expected or typical complexity:

| Operation | Complexity |
|---|---|
| Map-based user lookup | O(log n) |
| Map-based resource lookup | O(log n) |
| Ordered permission lookup | O(log p) |
| Role permission evaluation | O(r log p) |
| Audit insertion | Amortized O(1) |

Here, `n` represents stored identities or resources, `p` represents permissions, and `r` represents assigned roles.

The ordered containers provide deterministic behavior but require logarithmic lookup.

## Java 17 Implementation

The Java implementation models authorization as an enterprise service with explicit domain types.

### Domain types

Java records represent immutable permission definitions, API policies, authorization requests, and audit entries.

Classes represent mutable identity and resource state.

`AuthorizationException` provides a common failure type for rejected authorization operations.

The implementation uses concurrent maps for principal domain registries and concurrent sets for role assignments and explicit denials.

### AuthorizationService

The service owns:

- User registration.
- Role registration.
- Resource registration.
- API policy registration.
- Role assignment and revocation.
- Permission evaluation.
- Authorization decisions.
- Resource modification.
- Audit statistics.

The `authorize()` method is the central policy enforcement point.

`authorizeApi()` resolves endpoint policies before evaluating the corresponding permission.

`updateResource()` rejects unauthorized updates and changes the resource version only after authorization succeeds.

### Concurrency considerations

Concurrent collections support safe individual registry operations and role-assignment updates.

Resource version changes use synchronization.

The audit collection is synchronized when creating snapshots.

These controls do not make the complete authorization-and-update operation atomic across all objects.

A production service requiring strong consistency should use transactional persistence, locking, and an appropriate authorization-state versioning strategy.

### Enterprise considerations

The model supports explicit domain separation, structured audit events, endpoint policy registration, and independent authorization services.

Additional production controls may include:

- Centralized identity management.
- Multi-factor authentication.
- Short-lived access tokens.
- Credential rotation.
- Privileged-access monitoring.
- Policy versioning.
- Separation of administrative duties.
- Distributed cache invalidation.
- Durable audit retention.

## PostgreSQL Implementation

The PostgreSQL implementation models authorization using relational integrity and database-side policy evaluation.

### Relational schema

| Table | Responsibility |
|---|---|
| `tenants` | Organizational boundaries |
| `users` | User identities |
| `roles` | Organizational roles |
| `permissions` | Resource operations |
| `user_roles` | User-to-role assignments |
| `role_permissions` | Role-to-permission grants |
| `user_permission_denials` | Explicit permission restrictions |
| `resources` | Protected objects and ownership |
| `api_policies` | Endpoint-specific authorization rules |
| `status_checks` | Automated resource validation states |
| `authorization_audit` | Authorization decision history |

The relational structure separates identity, organizational assignment, permissions, ownership, endpoint configuration, and audit history.

### Integrity constraints

Primary keys uniquely identify records.

Foreign keys preserve referential integrity.

The composite foreign key on `resources(owner_id, tenant_id)` prevents assigning a resource to an owner from a different tenant.

Unique constraints prevent duplicate roles, permissions, endpoint policies, and role assignments.

Check constraints validate HTTP methods, permission identifiers, resource versions, and JSON object structure.

### Database triggers

`validate_role_assignment()` rejects assignments involving inactive or missing users and invalid assigners.

`maintain_resource_version()` automatically updates resource modification timestamps and increments resource versions.

These mechanisms provide database-level integrity enforcement independently of application-level validation.

### Authorization functions

`authorize_request()` evaluates a resource access decision using database records.

Its evaluation sequence is:

1. Validate user and tenant status.
2. Resolve the requested permission.
3. Check explicit permission denials.
4. Validate resource availability.
5. Enforce tenant isolation.
6. Evaluate active role assignments and role permissions.
7. Enforce ownership.
8. Return the decision and reason.

Expired role assignments are excluded from permission evaluation.

`authorize_api_request()` resolves a registered endpoint policy, invokes the central authorization function, and records the outcome.

### Reporting and operational queries

The script demonstrates:

- Resource ownership retrieval.
- Active role and permission inspection.
- Permission evaluation.
- Cross-tenant rejection.
- Ownership failure detection.
- Protected API authorization.
- Authorization decision aggregation.
- Repeated denial identification.
- Resource status-check aggregation.
- Transactional resource modification.

Indexes support common lookup patterns involving tenant membership, user roles, permissions, resource ownership, endpoint policies, audit history, and resource validation.

The database functions provide a reusable authorization layer, but application-level transactions remain important when authorization and protected data modification must be atomic.

## Authorization Decision Matrix

The expected decision behavior is:

| Authentication | Active user | Permission | Tenant | Ownership | Decision |
|---|---|---|---|---|---|
| Valid | Yes | Granted | Match | Match | Allow |
| Valid | Yes | Missing | Match | Match | Deny |
| Valid | Yes | Granted | Different | Match | Deny |
| Valid | Yes | Granted | Match | Different | Deny when required |
| Invalid | Yes | Granted | Match | Match | Deny |
| Valid | No | Granted | Match | Match | Deny |
| Valid | Yes | Explicitly denied | Match | Match | Deny |

A permission grant alone is insufficient when tenant isolation or ownership restrictions apply.

## Security Boundaries and Limitations

The implementations demonstrate authorization logic rather than a complete identity-management infrastructure.

The following distinctions are important:

| Security concern | Implementation responsibility |
|---|---|
| Authentication | Establish and validate the caller's identity |
| RBAC | Determine permissions derived from assigned roles |
| Ownership | Validate resource-specific ownership |
| Tenant isolation | Prevent access across organizational boundaries |
| API protection | Enforce endpoint authorization policies |
| Explicit denial | Reject a restricted operation |
| Audit | Preserve evidence of authorization decisions |

A production deployment must also address:

- Cryptographic verification of tokens.
- Secure password storage.
- Session expiration and revocation.
- CSRF protection where cookie-based authentication is used.
- Rate limiting and abuse prevention.
- Secure error handling.
- Audit-log integrity and retention.
- Protection against time-of-check/time-of-use vulnerabilities.
- Concurrent permission changes.
- Cache invalidation after role revocation.
- Least-privilege database access.
- Administrative privilege escalation.
- Secure resource ownership transfer.

Authorization decisions should fail closed when policy information is missing, invalid, or unavailable.

A protected API must never interpret a missing authorization policy as permission to proceed.

The database demonstration also distinguishes authorization evaluation from atomic enforcement. In concurrent production systems, permission evaluation and protected modification should be coordinated within an appropriate transaction and locking strategy.

## Practical Execution

| Deliverable | Runtime | Execution |
|---|---|---|
| Python | Python 3.10+ | Run the script directly |
| JavaScript | Node.js 18+ | Run with Node.js |
| C++17 | GCC or Clang | Compile with C++17 support |
| Java | JDK 17 | Compile and run `AuthorizationPlatform` |
| PostgreSQL | PostgreSQL 15+ | Execute the SQL script in a database |

The five implementations use independent execution environments while preserving the same fundamental security distinctions.

The Python version emphasizes domain modeling and simulation.

The JavaScript version emphasizes asynchronous API processing and event-driven auditing.

The C++ version emphasizes strongly typed policy evaluation and deterministic data structures.

The Java version emphasizes enterprise service boundaries, immutable domain definitions, and concurrency-aware state management.

The PostgreSQL version emphasizes relational integrity, centralized authorization evaluation, database functions, triggers, indexes, and audit reporting.
