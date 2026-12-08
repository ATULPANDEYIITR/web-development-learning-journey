"use strict";

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

class AuthorizationError extends Error {
    constructor(message, code = "AUTHORIZATION_ERROR") {
        super(message);
        this.name = "AuthorizationError";
        this.code = code;
    }
}

class ValidationError extends AuthorizationError {
    constructor(message) {
        super(message, "VALIDATION_ERROR");
    }
}

class AuthenticationError extends AuthorizationError {
    constructor(message) {
        super(message, "AUTHENTICATION_ERROR");
    }
}

class PermissionDenied extends AuthorizationError {
    constructor(message) {
        super(message, "PERMISSION_DENIED");
    }
}

class ResourceNotFound extends AuthorizationError {
    constructor(message) {
        super(message, "RESOURCE_NOT_FOUND");
    }
}

function validateString(value, field) {
    if (
        typeof value !== "string" ||
        value.trim().length === 0
    ) {
        throw new ValidationError(`${field} must be a non-empty string.`);
    }

    return value.trim();
}

function permissionKey(resource, action) {
    return `${validateString(resource, "resource")}:${validateString(action, "action")}`;
}

class AuthorizationEventBus extends EventEmitter {
    publish(event) {
        this.emit("authorization", Object.freeze({ ...event }));
    }
}

class AccessControlSystem {
    constructor() {
        this.users = new Map();
        this.roles = new Map();
        this.resources = new Map();
        this.routes = new Map();
        this.audit = [];
        this.events = new AuthorizationEventBus();

        this.events.on("authorization", event => {
            this.audit.push(event);
        });
    }

    registerRole(name, permissions) {
        validateString(name, "role name");

        if (this.roles.has(name)) {
            throw new ValidationError("Role already exists.");
        }

        if (!Array.isArray(permissions)) {
            throw new ValidationError("Permissions must be an array.");
        }

        this.roles.set(name, Object.freeze({
            name,
            permissions: new Set(permissions.map(p =>
                permissionKey(p.resource, p.action)
            ))
        }));
    }

    registerUser({
        id,
        username,
        tenantId,
        active = true,
        authenticated = true
    }) {
        validateString(id, "user id");
        validateString(username, "username");
        validateString(tenantId, "tenant id");

        if (this.users.has(id)) {
            throw new ValidationError("User already exists.");
        }

        this.users.set(id, {
            id,
            username,
            tenantId,
            active,
            authenticated,
            roles: new Set(),
            deniedPermissions: new Set()
        });
    }

    assignRole(userId, roleName) {
        const user = this.getUser(userId);

        if (!this.roles.has(roleName)) {
            throw new ValidationError("Unknown role.");
        }

        user.roles.add(roleName);
    }

    revokeRole(userId, roleName) {
        this.getUser(userId).roles.delete(roleName);
    }

    denyPermission(userId, resource, action) {
        const user = this.getUser(userId);
        user.deniedPermissions.add(permissionKey(resource, action));
    }

    registerResource({
        id,
        type,
        ownerId,
        tenantId,
        data = {},
        active = true
    }) {
        validateString(id, "resource id");
        validateString(type, "resource type");
        validateString(ownerId, "owner id");
        validateString(tenantId, "tenant id");

        if (this.resources.has(id)) {
            throw new ValidationError("Resource already exists.");
        }

        const owner = this.getUser(ownerId);

        if (owner.tenantId !== tenantId) {
            throw new ValidationError("Owner tenant mismatch.");
        }

        if (
            data === null ||
            typeof data !== "object" ||
            Array.isArray(data)
        ) {
            throw new ValidationError("Resource data must be an object.");
        }

        this.resources.set(id, {
            id,
            type,
            ownerId,
            tenantId,
            data: structuredClone(data),
            active,
            version: 1
        });
    }

    registerRoute({
        method,
        path,
        resource,
        action,
        ownershipRequired = false,
        tenantIsolation = true
    }) {
        const normalizedMethod = validateString(method, "method").toUpperCase();
        const normalizedPath = validateString(path, "path");

        const key = `${normalizedMethod} ${normalizedPath}`;

        if (this.routes.has(key)) {
            throw new ValidationError("Route already registered.");
        }

        this.routes.set(key, Object.freeze({
            method: normalizedMethod,
            path: normalizedPath,
            permission: permissionKey(resource, action),
            ownershipRequired,
            tenantIsolation
        }));
    }

    getUser(userId) {
        const user = this.users.get(userId);

        if (!user) {
            throw new AuthenticationError("Unknown user.");
        }

        return user;
    }

    hasPermission(user, permission) {
        for (const roleName of user.roles) {
            const role = this.roles.get(roleName);

            if (role && role.permissions.has(permission)) {
                return true;
            }
        }

        return false;
    }

    record(userId, resourceId, action, allowed, reason) {
        this.events.publish({
            id: crypto.randomUUID(),
            timestamp: new Date().toISOString(),
            userId,
            resourceId: resourceId ?? null,
            action,
            allowed,
            reason
        });
    }

    authorize({
        userId,
        resource,
        action,
        resourceId = null,
        ownershipRequired = false,
        tenantIsolation = true
    }) {
        const permission = permissionKey(resource, action);
        let allowed = false;
        let reason = "Authorization rejected.";

        try {
            const user = this.getUser(userId);

            if (!user.authenticated) {
                throw new AuthenticationError("Authentication required.");
            }

            if (!user.active) {
                throw new AuthenticationError("Account disabled.");
            }

            if (user.deniedPermissions.has(permission)) {
                throw new PermissionDenied("Explicit denial takes precedence.");
            }

            let target = null;

            if (resourceId !== null) {
                target = this.resources.get(resourceId);

                if (!target || !target.active) {
                    throw new ResourceNotFound("Resource unavailable.");
                }

                if (
                    tenantIsolation &&
                    target.tenantId !== user.tenantId
                ) {
                    throw new PermissionDenied("Cross-tenant access denied.");
                }
            }

            if (!this.hasPermission(user, permission)) {
                throw new PermissionDenied("Required role permission missing.");
            }

            if (ownershipRequired) {
                if (!target) {
                    throw new ValidationError("Ownership requires a resource.");
                }

                if (target.ownerId !== user.id) {
                    throw new PermissionDenied("Ownership verification failed.");
                }
            }

            allowed = true;
            reason = "Access granted.";

            return Object.freeze({
                allowed: true,
                userId,
                permission,
                resourceId
            });
        } catch (error) {
            reason = error.message;
            throw error;
        } finally {
            this.record(
                userId,
                resourceId,
                permission,
                allowed,
                reason
            );
        }
    }

    async handleRequest(request) {
        const method = validateString(request.method, "method").toUpperCase();
        const path = validateString(request.path, "path");
        const route = this.routes.get(`${method} ${path}`);

        if (!route) {
            throw new ResourceNotFound("API route not found.");
        }

        // Yielding through a Promise permits asynchronous middleware integration.
        await Promise.resolve();

        const [resource, action] = route.permission.split(":");

        this.authorize({
            userId: request.userId,
            resource,
            action,
            resourceId: request.resourceId ?? null,
            ownershipRequired: route.ownershipRequired,
            tenantIsolation: route.tenantIsolation
        });

        return {
            status: 200,
            message: "Request authorized.",
            method,
            path
        };
    }

    updateResource(userId, resourceId, data) {
        this.authorize({
            userId,
            resource: "document",
            action: "update",
            resourceId,
            ownershipRequired: true
        });

        if (
            data === null ||
            typeof data !== "object" ||
            Array.isArray(data)
        ) {
            throw new ValidationError("Invalid resource payload.");
        }

        const resource = this.resources.get(resourceId);

        // Replace the object rather than exposing mutable internal state.
        const updated = {
            ...resource,
            data: structuredClone(data),
            version: resource.version + 1
        };

        this.resources.set(resourceId, updated);

        return structuredClone(updated);
    }

    getAuditStatistics() {
        const denied = this.audit.filter(event => !event.allowed).length;

        return Object.freeze({
            total: this.audit.length,
            granted: this.audit.length - denied,
            denied
        });
    }
}

async function main() {
    const system = new AccessControlSystem();

    system.registerRole("reader", [
        { resource: "document", action: "read" }
    ]);

    system.registerRole("editor", [
        { resource: "document", action: "read" },
        { resource: "document", action: "update" }
    ]);

    system.registerRole("administrator", [
        { resource: "document", action: "read" },
        { resource: "document", action: "update" },
        { resource: "user", action: "manage" }
    ]);

    system.registerUser({
        id: "U101",
        username: "alice",
        tenantId: "TENANT_A"
    });

    system.registerUser({
        id: "U102",
        username: "bob",
        tenantId: "TENANT_A"
    });

    system.registerUser({
        id: "U103",
        username: "charlie",
        tenantId: "TENANT_B"
    });

    system.assignRole("U101", "editor");
    system.assignRole("U102", "reader");
    system.assignRole("U103", "administrator");

    system.registerResource({
        id: "DOC101",
        type: "document",
        ownerId: "U101",
        tenantId: "TENANT_A",
        data: { title: "Security Architecture" }
    });

    system.registerRoute({
        method: "GET",
        path: "/api/documents",
        resource: "document",
        action: "read"
    });

    system.registerRoute({
        method: "PUT",
        path: "/api/documents",
        resource: "document",
        action: "update",
        ownershipRequired: true
    });

    const scenarios = [
        {
            name: "Valid read",
            run: () => system.authorize({
                userId: "U101",
                resource: "document",
                action: "read",
                resourceId: "DOC101"
            })
        },
        {
            name: "Unauthorized reader update",
            run: () => system.authorize({
                userId: "U102",
                resource: "document",
                action: "update",
                resourceId: "DOC101"
            })
        },
        {
            name: "Cross-tenant access",
            run: () => system.authorize({
                userId: "U103",
                resource: "document",
                action: "read",
                resourceId: "DOC101"
            })
        },
        {
            name: "Unknown resource",
            run: () => system.authorize({
                userId: "U101",
                resource: "document",
                action: "read",
                resourceId: "MISSING"
            })
        }
    ];

    for (const scenario of scenarios) {
        try {
            const result = await scenario.run();
            console.log(scenario.name, "GRANTED", result);
        } catch (error) {
            console.log(scenario.name, "DENIED", error.code);
        }
    }

    const apiResult = await system.handleRequest({
        userId: "U101",
        method: "GET",
        path: "/api/documents",
        resourceId: "DOC101"
    });

    console.log("\nProtected API:", apiResult);

    const updated = system.updateResource(
        "U101",
        "DOC101",
        { title: "Revised Security Architecture" }
    );

    console.log("\nUpdated resource:", updated);

    system.denyPermission(
        "U101",
        "document",
        "read"
    );

    try {
        system.authorize({
            userId: "U101",
            resource: "document",
            action: "read"
        });
    } catch (error) {
        console.log("\nExplicit denial:", error.message);
    }

    console.log("\nAudit statistics:", system.getAuditStatistics());
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
