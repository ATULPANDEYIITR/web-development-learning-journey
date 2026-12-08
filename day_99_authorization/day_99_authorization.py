from __future__ import annotations

import json
import logging
import uuid
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from enum import Enum
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)
logger = logging.getLogger("authorization")


class AuthorizationError(Exception):
    pass


class AuthenticationError(AuthorizationError):
    pass


class PermissionDenied(AuthorizationError):
    pass


class ResourceNotFound(AuthorizationError):
    pass


class ValidationError(AuthorizationError):
    pass


class Effect(Enum):
    ALLOW = "allow"
    DENY = "deny"


@dataclass(frozen=True)
class Permission:
    resource: str
    action: str

    def __post_init__(self):
        if not self.resource or not self.action:
            raise ValidationError("Permission fields cannot be empty.")

    @property
    def key(self) -> str:
        return f"{self.resource}:{self.action}"


@dataclass
class Role:
    name: str
    permissions: set[Permission] = field(default_factory=set)


@dataclass
class User:
    user_id: str
    username: str
    tenant_id: str
    roles: set[str] = field(default_factory=set)
    active: bool = True
    authenticated: bool = True
    denied_permissions: set[Permission] = field(default_factory=set)


@dataclass
class Resource:
    resource_id: str
    resource_type: str
    owner_id: str
    tenant_id: str
    data: dict
    active: bool = True
    version: int = 1


@dataclass(frozen=True)
class APIEndpoint:
    path: str
    method: str
    permission: Permission
    authentication_required: bool = True
    ownership_required: bool = False
    tenant_isolation: bool = True


@dataclass
class AuditEvent:
    event_id: str
    timestamp: str
    user_id: str
    resource_id: Optional[str]
    action: str
    allowed: bool
    reason: str


class AuthorizationEngine:
    """
    RBAC authorization combined with tenant isolation,
    resource ownership, explicit denials and endpoint policies.

    Decision precedence:
    1. Authentication
    2. Account status
    3. Explicit permission denial
    4. Tenant isolation
    5. Role permission
    6. Ownership restriction
    """

    def __init__(self):
        self.users: dict[str, User] = {}
        self.roles: dict[str, Role] = {}
        self.resources: dict[str, Resource] = {}
        self.endpoints: dict[tuple[str, str], APIEndpoint] = {}
        self.audit_log: list[AuditEvent] = []

    def register_role(self, role: Role):
        if role.name in self.roles:
            raise ValidationError("Role already exists.")
        self.roles[role.name] = role

    def register_user(self, user: User):
        if user.user_id in self.users:
            raise ValidationError("User already exists.")
        if not user.username or not user.tenant_id:
            raise ValidationError("Invalid user details.")
        self.users[user.user_id] = user

    def assign_role(self, user_id: str, role_name: str):
        user = self._get_user(user_id)
        if role_name not in self.roles:
            raise ValidationError("Unknown role.")
        user.roles.add(role_name)

    def revoke_role(self, user_id: str, role_name: str):
        user = self._get_user(user_id)
        user.roles.discard(role_name)

    def deny_permission(self, user_id: str, permission: Permission):
        self._get_user(user_id).denied_permissions.add(permission)

    def register_resource(self, resource: Resource):
        if resource.resource_id in self.resources:
            raise ValidationError("Resource already exists.")
        if resource.owner_id not in self.users:
            raise ValidationError("Resource owner does not exist.")
        if self.users[resource.owner_id].tenant_id != resource.tenant_id:
            raise ValidationError("Owner and resource tenants differ.")
        self.resources[resource.resource_id] = resource

    def register_endpoint(self, endpoint: APIEndpoint):
        key = (endpoint.method.upper(), endpoint.path)
        if key in self.endpoints:
            raise ValidationError("Endpoint already registered.")
        self.endpoints[key] = endpoint

    def _get_user(self, user_id: str) -> User:
        user = self.users.get(user_id)
        if user is None:
            raise AuthenticationError("Unknown user.")
        return user

    def _has_permission(self, user: User, permission: Permission) -> bool:
        for role_name in user.roles:
            role = self.roles.get(role_name)
            if role and permission in role.permissions:
                return True
        return False

    def _record(
        self,
        user_id: str,
        resource_id: Optional[str],
        action: str,
        allowed: bool,
        reason: str
    ):
        self.audit_log.append(
            AuditEvent(
                event_id=str(uuid.uuid4()),
                timestamp=datetime.now(timezone.utc).isoformat(),
                user_id=user_id,
                resource_id=resource_id,
                action=action,
                allowed=allowed,
                reason=reason
            )
        )

    def authorize(
        self,
        user_id: str,
        permission: Permission,
        resource_id: Optional[str] = None,
        ownership_required: bool = False,
        tenant_isolation: bool = True
    ) -> bool:
        reason = "Authorization rejected."

        try:
            user = self._get_user(user_id)

            if not user.authenticated:
                raise AuthenticationError("Authentication required.")

            if not user.active:
                raise AuthenticationError("Account is disabled.")

            if permission in user.denied_permissions:
                raise PermissionDenied("Explicit permission denial.")

            resource = None
            if resource_id is not None:
                resource = self.resources.get(resource_id)
                if resource is None or not resource.active:
                    raise ResourceNotFound("Resource unavailable.")

                if tenant_isolation and resource.tenant_id != user.tenant_id:
                    raise PermissionDenied("Cross-tenant access denied.")

            if not self._has_permission(user, permission):
                raise PermissionDenied("Required role permission missing.")

            if ownership_required:
                if resource is None:
                    raise ValidationError("Ownership requires a resource.")
                if resource.owner_id != user.user_id:
                    raise PermissionDenied("Resource ownership required.")

            reason = "Access granted."
            return True

        except AuthorizationError as exc:
            reason = str(exc)
            raise

        finally:
            self._record(
                user_id,
                resource_id,
                permission.key,
                reason == "Access granted.",
                reason
            )

    def call_api(
        self,
        user_id: str,
        method: str,
        path: str,
        resource_id: Optional[str] = None
    ) -> dict:
        endpoint = self.endpoints.get((method.upper(), path))

        if endpoint is None:
            raise ResourceNotFound("API endpoint not registered.")

        if endpoint.authentication_required:
            user = self._get_user(user_id)
            if not user.authenticated:
                raise AuthenticationError("Authentication required.")

        self.authorize(
            user_id=user_id,
            permission=endpoint.permission,
            resource_id=resource_id,
            ownership_required=endpoint.ownership_required,
            tenant_isolation=endpoint.tenant_isolation
        )

        return {
            "status": 200,
            "message": "Request authorized.",
            "user_id": user_id,
            "endpoint": path,
            "resource_id": resource_id
        }

    def update_resource(
        self,
        user_id: str,
        resource_id: str,
        new_data: dict
    ) -> Resource:
        self.authorize(
            user_id,
            Permission("document", "update"),
            resource_id,
            ownership_required=True
        )

        resource = self.resources[resource_id]
        resource.data = dict(new_data)
        resource.version += 1
        return resource

    def audit_report(self) -> dict:
        total = len(self.audit_log)
        denied = sum(not event.allowed for event in self.audit_log)

        return {
            "total_requests": total,
            "granted": total - denied,
            "denied": denied,
            "events": [asdict(event) for event in self.audit_log]
        }


def build_demo() -> AuthorizationEngine:
    engine = AuthorizationEngine()

    reader = Permission("document", "read")
    editor = Permission("document", "update")
    administrator = Permission("user", "manage")

    engine.register_role(Role("reader", {reader}))
    engine.register_role(Role("editor", {reader, editor}))
    engine.register_role(Role("admin", {
        reader, editor, administrator
    }))

    engine.register_user(
        User("U001", "alice", "TENANT_A")
    )
    engine.register_user(
        User("U002", "bob", "TENANT_A")
    )
    engine.register_user(
        User("U003", "charlie", "TENANT_B")
    )
    engine.register_user(
        User("U004", "disabled", "TENANT_A", active=False)
    )

    engine.assign_role("U001", "editor")
    engine.assign_role("U002", "reader")
    engine.assign_role("U003", "admin")

    engine.register_resource(
        Resource(
            "DOC001",
            "document",
            "U001",
            "TENANT_A",
            {"title": "Confidential Architecture"}
        )
    )

    engine.register_resource(
        Resource(
            "DOC002",
            "document",
            "U002",
            "TENANT_A",
            {"title": "Public Documentation"}
        )
    )

    engine.register_endpoint(
        APIEndpoint(
            "/api/documents/read",
            "GET",
            reader
        )
    )

    engine.register_endpoint(
        APIEndpoint(
            "/api/documents/update",
            "PUT",
            editor,
            ownership_required=True
        )
    )

    engine.register_endpoint(
        APIEndpoint(
            "/api/users/manage",
            "POST",
            administrator
        )
    )

    return engine


def run_tests(engine: AuthorizationEngine):
    assert engine.authorize(
        "U001",
        Permission("document", "read"),
        "DOC001"
    )

    assert engine.call_api(
        "U001",
        "PUT",
        "/api/documents/update",
        "DOC001"
    )["status"] == 200

    try:
        engine.authorize(
            "U002",
            Permission("document", "update"),
            "DOC001",
            ownership_required=True
        )
        raise AssertionError("Unauthorized update was accepted.")
    except PermissionDenied:
        pass

    try:
        engine.authorize(
            "U003",
            Permission("document", "read"),
            "DOC001"
        )
        raise AssertionError("Cross-tenant access was accepted.")
    except PermissionDenied:
        pass

    try:
        engine.authorize(
            "U004",
            Permission("document", "read")
        )
        raise AssertionError("Disabled account was accepted.")
    except AuthenticationError:
        pass

    engine.deny_permission(
        "U001",
        Permission("document", "read")
    )

    try:
        engine.authorize(
            "U001",
            Permission("document", "read")
        )
        raise AssertionError("Explicit denial was ignored.")
    except PermissionDenied:
        pass

    try:
        engine.authorize(
            "UNKNOWN",
            Permission("document", "read")
        )
        raise AssertionError("Unknown user was accepted.")
    except AuthenticationError:
        pass

    try:
        engine.authorize(
            "U001",
            Permission("document", "read"),
            "MISSING"
        )
        raise AssertionError("Missing resource was accepted.")
    except ResourceNotFound:
        pass

    print("All authorization tests passed.")


def main():
    engine = build_demo()

    run_tests(engine)

    print("\nAuthorized API request:")
    print(json.dumps(
        engine.call_api(
            "U001",
            "GET",
            "/api/documents/read",
            "DOC001"
        ),
        indent=2
    ))

    print("\nResource update:")
    updated = engine.update_resource(
        "U001",
        "DOC001",
        {"title": "Updated Architecture"}
    )
    print(updated.data, "Version:", updated.version)

    print("\nAudit report:")
    print(json.dumps(engine.audit_report(), indent=2))


if __name__ == "__main__":
    main()
