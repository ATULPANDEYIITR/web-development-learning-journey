import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.LongAdder;
import java.util.stream.Collectors;

public class AuthorizationPlatform {

    enum Action {
        READ,
        CREATE,
        UPDATE,
        DELETE,
        MANAGE_USERS
    }

    enum Decision {
        ALLOW,
        DENY
    }

    enum ResourceState {
        ACTIVE,
        INACTIVE
    }

    record Permission(String resource, Action action) {
        Permission {
            if (resource == null || resource.isBlank()) {
                throw new IllegalArgumentException(
                    "Resource cannot be empty."
                );
            }

            Objects.requireNonNull(action, "Action is required.");
        }

        String key() {
            return resource + ":" + action.name();
        }
    }

    record AuditEntry(
        String id,
        Instant timestamp,
        String userId,
        String resourceId,
        String permission,
        Decision decision,
        String reason
    ) {}

    record ApiPolicy(
        String method,
        String path,
        Permission permission,
        boolean ownershipRequired,
        boolean tenantIsolation
    ) {
        ApiPolicy {
            if (method == null || method.isBlank() ||
                path == null || path.isBlank()) {
                throw new IllegalArgumentException(
                    "Invalid API policy."
                );
            }

            method = method.toUpperCase();
            Objects.requireNonNull(permission);
        }
    }

    record AuthorizationRequest(
        String userId,
        Permission permission,
        String resourceId,
        boolean ownershipRequired,
        boolean tenantIsolation
    ) {}

    static class AuthorizationException extends RuntimeException {
        AuthorizationException(String message) {
            super(message);
        }
    }

    static class User {
        private final String id;
        private final String tenantId;
        private volatile boolean active;
        private volatile boolean authenticated;

        private final Set<String> roles =
            ConcurrentHashMap.newKeySet();

        private final Set<Permission> explicitDenials =
            ConcurrentHashMap.newKeySet();

        User(
            String id,
            String tenantId,
            boolean active,
            boolean authenticated
        ) {
            this.id = Objects.requireNonNull(id);
            this.tenantId = Objects.requireNonNull(tenantId);
            this.active = active;
            this.authenticated = authenticated;
        }

        String id() {
            return id;
        }

        String tenantId() {
            return tenantId;
        }

        boolean active() {
            return active;
        }

        boolean authenticated() {
            return authenticated;
        }

        void addRole(String role) {
            roles.add(role);
        }

        void removeRole(String role) {
            roles.remove(role);
        }

        void deny(Permission permission) {
            explicitDenials.add(permission);
        }

        Set<String> roles() {
            return Collections.unmodifiableSet(roles);
        }

        boolean isExplicitlyDenied(Permission permission) {
            return explicitDenials.contains(permission);
        }
    }

    static class Role {
        private final String name;
        private final Set<Permission> permissions;

        Role(String name, Set<Permission> permissions) {
            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(
                    "Role name cannot be empty."
                );
            }

            this.name = name;
            this.permissions = Set.copyOf(permissions);
        }

        String name() {
            return name;
        }

        boolean grants(Permission permission) {
            return permissions.contains(permission);
        }
    }

    static class ProtectedResource {
        private final String id;
        private final String type;
        private final String ownerId;
        private final String tenantId;
        private volatile ResourceState state;
        private volatile long version;

        ProtectedResource(
            String id,
            String type,
            String ownerId,
            String tenantId
        ) {
            this.id = Objects.requireNonNull(id);
            this.type = Objects.requireNonNull(type);
            this.ownerId = Objects.requireNonNull(ownerId);
            this.tenantId = Objects.requireNonNull(tenantId);
            this.state = ResourceState.ACTIVE;
            this.version = 1;
        }

        String id() {
            return id;
        }

        String ownerId() {
            return ownerId;
        }

        String tenantId() {
            return tenantId;
        }

        ResourceState state() {
            return state;
        }

        synchronized long update() {
            if (state != ResourceState.ACTIVE) {
                throw new AuthorizationException(
                    "Inactive resource cannot be modified."
                );
            }

            return ++version;
        }
    }

    static class AuthorizationService {
        private final Map<String, User> users =
            new ConcurrentHashMap<>();

        private final Map<String, Role> roles =
            new ConcurrentHashMap<>();

        private final Map<String, ProtectedResource> resources =
            new ConcurrentHashMap<>();

        private final Map<String, ApiPolicy> policies =
            new ConcurrentHashMap<>();

        private final List<AuditEntry> audit =
            Collections.synchronizedList(new ArrayList<>());

        private final LongAdder granted = new LongAdder();
        private final LongAdder denied = new LongAdder();

        void registerRole(Role role) {
            if (roles.putIfAbsent(role.name(), role) != null) {
                throw new IllegalArgumentException(
                    "Duplicate role."
                );
            }
        }

        void registerUser(User user) {
            if (users.putIfAbsent(user.id(), user) != null) {
                throw new IllegalArgumentException(
                    "Duplicate user."
                );
            }
        }

        void registerResource(ProtectedResource resource) {
            User owner = getUser(resource.ownerId());

            if (!owner.tenantId().equals(resource.tenantId())) {
                throw new IllegalArgumentException(
                    "Resource owner tenant mismatch."
                );
            }

            if (resources.putIfAbsent(
                resource.id(), resource
            ) != null) {
                throw new IllegalArgumentException(
                    "Duplicate resource."
                );
            }
        }

        void registerApiPolicy(ApiPolicy policy) {
            String key = policy.method() + " " + policy.path();

            if (policies.putIfAbsent(key, policy) != null) {
                throw new IllegalArgumentException(
                    "Duplicate API policy."
                );
            }
        }

        private User getUser(String id) {
            User user = users.get(id);

            if (user == null) {
                throw new AuthorizationException(
                    "Unknown user."
                );
            }

            return user;
        }

        private ProtectedResource getResource(String id) {
            ProtectedResource resource = resources.get(id);

            if (resource == null ||
                resource.state() != ResourceState.ACTIVE) {
                throw new AuthorizationException(
                    "Resource unavailable."
                );
            }

            return resource;
        }

        void assignRole(String userId, String roleName) {
            User user = getUser(userId);

            if (!roles.containsKey(roleName)) {
                throw new IllegalArgumentException(
                    "Unknown role."
                );
            }

            user.addRole(roleName);
        }

        void revokeRole(String userId, String roleName) {
            getUser(userId).removeRole(roleName);
        }

        void denyPermission(
            String userId,
            Permission permission
        ) {
            getUser(userId).deny(permission);
        }

        private boolean hasPermission(
            User user,
            Permission permission
        ) {
            return user.roles()
                .stream()
                .map(roles::get)
                .filter(Objects::nonNull)
                .anyMatch(role -> role.grants(permission));
        }

        private void record(
            AuthorizationRequest request,
            Decision decision,
            String reason
        ) {
            AuditEntry entry = new AuditEntry(
                UUID.randomUUID().toString(),
                Instant.now(),
                request.userId(),
                request.resourceId(),
                request.permission().key(),
                decision,
                reason
            );

            audit.add(entry);

            if (decision == Decision.ALLOW) {
                granted.increment();
            } else {
                denied.increment();
            }
        }

        Decision authorize(AuthorizationRequest request) {
            Decision decision = Decision.DENY;
            String reason = "Authorization rejected.";

            try {
                User user = getUser(request.userId());

                if (!user.authenticated()) {
                    throw new AuthorizationException(
                        "Authentication required."
                    );
                }

                if (!user.active()) {
                    throw new AuthorizationException(
                        "Account disabled."
                    );
                }

                if (user.isExplicitlyDenied(
                    request.permission()
                )) {
                    throw new AuthorizationException(
                        "Explicit denial takes precedence."
                    );
                }

                ProtectedResource resource = null;

                if (request.resourceId() != null) {
                    resource = getResource(request.resourceId());

                    if (request.tenantIsolation() &&
                        !resource.tenantId().equals(user.tenantId())) {
                        throw new AuthorizationException(
                            "Cross-tenant access denied."
                        );
                    }
                }

                if (!hasPermission(user, request.permission())) {
                    throw new AuthorizationException(
                        "Required role permission missing."
                    );
                }

                if (request.ownershipRequired()) {
                    if (resource == null) {
                        throw new AuthorizationException(
                            "Ownership requires a resource."
                        );
                    }

                    if (!resource.ownerId().equals(user.id())) {
                        throw new AuthorizationException(
                            "Resource ownership required."
                        );
                    }
                }

                decision = Decision.ALLOW;
                reason = "Access granted.";

            } catch (AuthorizationException exception) {
                reason = exception.getMessage();
            }

            record(request, decision, reason);
            return decision;
        }

        Decision authorizeApi(
            String userId,
            String method,
            String path,
            String resourceId
        ) {
            String key = method.toUpperCase() + " " + path;
            ApiPolicy policy = policies.get(key);

            if (policy == null) {
                throw new AuthorizationException(
                    "Unregistered API endpoint."
                );
            }

            return authorize(new AuthorizationRequest(
                userId,
                policy.permission(),
                resourceId,
                policy.ownershipRequired(),
                policy.tenantIsolation()
            ));
        }

        long updateResource(String userId, String resourceId) {
            Decision decision = authorize(
                new AuthorizationRequest(
                    userId,
                    new Permission("document", Action.UPDATE),
                    resourceId,
                    true,
                    true
                )
            );

            if (decision == Decision.DENY) {
                throw new AuthorizationException(
                    "Update operation rejected."
                );
            }

            return getResource(resourceId).update();
        }

        List<AuditEntry> auditSnapshot() {
            synchronized (audit) {
                return List.copyOf(audit);
            }
        }

        Map<String, Long> statistics() {
            Map<String, Long> result = new HashMap<>();
            result.put("granted", granted.sum());
            result.put("denied", denied.sum());
            result.put("total", granted.sum() + denied.sum());
            return Map.copyOf(result);
        }

        List<AuditEntry> deniedEvents() {
            synchronized (audit) {
                return audit.stream()
                    .filter(e -> e.decision() == Decision.DENY)
                    .collect(Collectors.toList());
            }
        }
    }

    public static void main(String[] args) {
        AuthorizationService service = new AuthorizationService();

        Permission read = new Permission(
            "document", Action.READ
        );

        Permission update = new Permission(
            "document", Action.UPDATE
        );

        Permission manageUsers = new Permission(
            "user", Action.MANAGE_USERS
        );

        service.registerRole(new Role(
            "reader",
            Set.of(read)
        ));

        service.registerRole(new Role(
            "editor",
            Set.of(read, update)
        ));

        service.registerRole(new Role(
            "administrator",
            Set.of(read, update, manageUsers)
        ));

        service.registerUser(new User(
            "U301", "TENANT_A", true, true
        ));

        service.registerUser(new User(
            "U302", "TENANT_A", true, true
        ));

        service.registerUser(new User(
            "U303", "TENANT_B", true, true
        ));

        service.registerUser(new User(
            "U304", "TENANT_A", false, true
        ));

        service.assignRole("U301", "editor");
        service.assignRole("U302", "reader");
        service.assignRole("U303", "administrator");

        service.registerResource(new ProtectedResource(
            "DOC301",
            "document",
            "U301",
            "TENANT_A"
        ));

        service.registerApiPolicy(new ApiPolicy(
            "GET",
            "/api/documents",
            read,
            false,
            true
        ));

        service.registerApiPolicy(new ApiPolicy(
            "PUT",
            "/api/documents",
            update,
            true,
            true
        ));

        List<AuthorizationRequest> scenarios = List.of(
            new AuthorizationRequest(
                "U301", read, "DOC301", false, true
            ),
            new AuthorizationRequest(
                "U302", update, "DOC301", false, true
            ),
            new AuthorizationRequest(
                "U303", read, "DOC301", false, true
            ),
            new AuthorizationRequest(
                "U304", read, "DOC301", false, true
            ),
            new AuthorizationRequest(
                "U302", read, "DOC301", true, true
            )
        );

        for (AuthorizationRequest request : scenarios) {
            System.out.println(
                request.userId() + " " +
                request.permission().key() + " => " +
                service.authorize(request)
            );
        }

        System.out.println(
            "\nProtected API decision: " +
            service.authorizeApi(
                "U301",
                "GET",
                "/api/documents",
                "DOC301"
            )
        );

        System.out.println(
            "Updated resource version: " +
            service.updateResource("U301", "DOC301")
        );

        service.denyPermission("U301", read);

        System.out.println(
            "Explicit denial: " +
            service.authorize(new AuthorizationRequest(
                "U301", read, null, false, true
            ))
        );

        System.out.println("\nStatistics:");
        service.statistics().forEach(
            (key, value) ->
                System.out.println(key + ": " + value)
        );

        System.out.println("\nDenied events:");
        service.deniedEvents().forEach(System.out::println);
    }
}
