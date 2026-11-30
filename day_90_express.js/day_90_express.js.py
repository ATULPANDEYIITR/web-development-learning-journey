#!/usr/bin/env python3
"""
Express.js Architecture Simulator
Models HTTP requests, routing, middleware, controllers, validation,
centralized error handling, authentication, and response processing.

Python 3.10+
Uses only the Python standard library.
"""

from __future__ import annotations

import json
import logging
import re
import time
import uuid

from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable, Optional
from urllib.parse import urlparse, parse_qs


# ---------------------------------------------------------
# Logging
# ---------------------------------------------------------

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s | %(levelname)s | %(message)s"
)

logger = logging.getLogger("express-simulator")


# ---------------------------------------------------------
# HTTP Domain Models
# ---------------------------------------------------------

class HttpMethod(str, Enum):
    GET = "GET"
    POST = "POST"
    PUT = "PUT"
    PATCH = "PATCH"
    DELETE = "DELETE"


class RequestState(str, Enum):
    RECEIVED = "RECEIVED"
    PROCESSING = "PROCESSING"
    COMPLETED = "COMPLETED"
    FAILED = "FAILED"


@dataclass
class Request:
    method: str
    path: str
    headers: dict[str, str] = field(default_factory=dict)
    body: dict[str, Any] = field(default_factory=dict)
    params: dict[str, str] = field(default_factory=dict)
    query: dict[str, list[str]] = field(default_factory=dict)
    context: dict[str, Any] = field(default_factory=dict)
    state: RequestState = RequestState.RECEIVED
    request_id: str = field(default_factory=lambda: str(uuid.uuid4()))

    def __post_init__(self):
        self.method = self.method.upper()

        if self.method not in {m.value for m in HttpMethod}:
            raise ValueError("Unsupported HTTP method")

        parsed = urlparse(self.path)
        self.path = parsed.path or "/"
        self.query = parse_qs(parsed.query)

        self.headers = {
            key.lower(): value
            for key, value in self.headers.items()
        }


@dataclass
class Response:
    status_code: int = 200
    headers: dict[str, str] = field(default_factory=dict)
    body: Any = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "statusCode": self.status_code,
            "headers": self.headers,
            "body": self.body
        }


# ---------------------------------------------------------
# Application Exceptions
# ---------------------------------------------------------

class HttpError(Exception):

    def __init__(
        self,
        status_code: int,
        message: str,
        code: str = "HTTP_ERROR"
    ):
        super().__init__(message)
        self.status_code = status_code
        self.code = code


class ValidationError(HttpError):

    def __init__(self, message: str):
        super().__init__(400, message, "VALIDATION_ERROR")


class AuthenticationError(HttpError):

    def __init__(self, message: str = "Authentication required"):
        super().__init__(401, message, "UNAUTHORIZED")


class NotFoundError(HttpError):

    def __init__(self, message: str = "Resource not found"):
        super().__init__(404, message, "NOT_FOUND")


# ---------------------------------------------------------
# In-Memory Repository
# ---------------------------------------------------------

@dataclass
class User:
    id: int
    name: str
    email: str
    active: bool = True


class UserRepository:

    def __init__(self):
        self._users: dict[int, User] = {}
        self._next_id = 1

    def create(self, name: str, email: str) -> User:

        normalized_email = email.strip().lower()

        if any(
            user.email == normalized_email
            for user in self._users.values()
        ):
            raise HttpError(
                409,
                "Email already exists",
                "DUPLICATE_EMAIL"
            )

        user = User(
            id=self._next_id,
            name=name.strip(),
            email=normalized_email
        )

        self._users[user.id] = user
        self._next_id += 1

        return user

    def get(self, user_id: int) -> User:

        user = self._users.get(user_id)

        if user is None:
            raise NotFoundError("User does not exist")

        return user

    def list(self) -> list[User]:
        return list(self._users.values())

    def delete(self, user_id: int) -> None:

        if user_id not in self._users:
            raise NotFoundError("User does not exist")

        del self._users[user_id]


# ---------------------------------------------------------
# Controller Layer
# ---------------------------------------------------------

class UserController:

    def __init__(self, repository: UserRepository):
        self.repository = repository

    @staticmethod
    def serialize(user: User) -> dict[str, Any]:
        return {
            "id": user.id,
            "name": user.name,
            "email": user.email,
            "active": user.active
        }

    def create(self, request: Request) -> Response:

        name = request.body.get("name")
        email = request.body.get("email")

        if not isinstance(name, str) or not name.strip():
            raise ValidationError("Name is required")

        if len(name.strip()) > 100:
            raise ValidationError("Name exceeds 100 characters")

        if not isinstance(email, str):
            raise ValidationError("Email must be a string")

        email = email.strip()

        if len(email) > 254 or not re.fullmatch(
            r"[^@\s]+@[^@\s]+\.[^@\s]+",
            email
        ):
            raise ValidationError("Invalid email address")

        user = self.repository.create(name, email)

        return Response(
            status_code=201,
            body={
                "success": True,
                "data": self.serialize(user)
            }
        )

    def get(self, request: Request) -> Response:

        user_id = int(request.params["id"])
        user = self.repository.get(user_id)

        return Response(
            body={
                "success": True,
                "data": self.serialize(user)
            }
        )

    def list(self, request: Request) -> Response:

        users = self.repository.list()

        return Response(
            body={
                "success": True,
                "count": len(users),
                "data": [
                    self.serialize(user)
                    for user in users
                ]
            }
        )

    def delete(self, request: Request) -> Response:

        user_id = int(request.params["id"])
        self.repository.delete(user_id)

        return Response(
            status_code=200,
            body={
                "success": True,
                "message": "User deleted"
            }
        )


# ---------------------------------------------------------
# Middleware Infrastructure
# ---------------------------------------------------------

Next = Callable[[], Response]
Middleware = Callable[[Request, Next], Response]


def request_id_middleware(request: Request, next_handler: Next) -> Response:

    request.context["request_id"] = request.request_id

    response = next_handler()

    response.headers["X-Request-ID"] = request.request_id

    return response


def security_middleware(request: Request, next_handler: Next) -> Response:

    response = next_handler()

    response.headers.update({
        "X-Content-Type-Options": "nosniff",
        "X-Frame-Options": "DENY",
        "Referrer-Policy": "no-referrer"
    })

    return response


def logging_middleware(request: Request, next_handler: Next) -> Response:

    start = time.perf_counter()

    logger.info(
        "Incoming request: %s %s",
        request.method,
        request.path
    )

    response = next_handler()

    duration = (time.perf_counter() - start) * 1000

    logger.info(
        "Completed request=%s status=%s duration=%.2fms",
        request.request_id,
        response.status_code,
        duration
    )

    return response


def authentication_middleware(
    request: Request,
    next_handler: Next
) -> Response:

    protected = request.path.startswith("/api/admin")

    if protected:
        token = request.headers.get("authorization", "")

        if token != "Bearer demo-admin-token":
            raise AuthenticationError()

        request.context["authenticated"] = True

    return next_handler()


# ---------------------------------------------------------
# Route Registry
# ---------------------------------------------------------

@dataclass
class Route:
    method: str
    pattern: re.Pattern
    parameter_names: list[str]
    handler: Callable[[Request], Response]


class Router:

    def __init__(self):
        self._routes: list[Route] = []

    def add(
        self,
        method: str,
        path: str,
        handler: Callable[[Request], Response]
    ) -> None:

        if method not in {m.value for m in HttpMethod}:
            raise ValueError("Invalid route method")

        names = re.findall(r":([A-Za-z_][A-Za-z0-9_]*)", path)

        if len(names) != len(set(names)):
            raise ValueError("Duplicate route parameter")

        expression = re.sub(
            r":([A-Za-z_][A-Za-z0-9_]*)",
            r"(?P<\1>[^/]+)",
            path
        )

        pattern = re.compile("^" + expression.rstrip("/") + "/?$")

        self._routes.append(
            Route(method, pattern, names, handler)
        )

    def resolve(self, request: Request) -> Response:

        for route in self._routes:

            if route.method != request.method:
                continue

            match = route.pattern.fullmatch(request.path)

            if match:
                request.params = match.groupdict()

                return route.handler(request)

        raise NotFoundError("Route not found")


# ---------------------------------------------------------
# Express-Style Application
# ---------------------------------------------------------

class Application:

    def __init__(self):

        self.router = Router()
        self.middleware: list[Middleware] = []
        self.repository = UserRepository()
        self.controller = UserController(self.repository)

        self._register_routes()

    def use(self, middleware: Middleware) -> None:
        self.middleware.append(middleware)

    def _register_routes(self):

        self.router.add(
            "GET",
            "/api/users",
            self.controller.list
        )

        self.router.add(
            "POST",
            "/api/users",
            self.controller.create
        )

        self.router.add(
            "GET",
            "/api/users/:id",
            self.controller.get
        )

        self.router.add(
            "DELETE",
            "/api/users/:id",
            self.controller.delete
        )

        self.router.add(
            "GET",
            "/api/admin/dashboard",
            lambda request: Response(
                body={
                    "success": True,
                    "message": "Authorized administrator"
                }
            )
        )

    def _dispatch(self, request: Request) -> Response:

        request.state = RequestState.PROCESSING

        def execute(index: int) -> Response:

            if index == len(self.middleware):
                return self.router.resolve(request)

            current = self.middleware[index]

            return current(
                request,
                lambda: execute(index + 1)
            )

        return execute(0)

    def error_handler(
        self,
        request: Request,
        error: Exception
    ) -> Response:

        if isinstance(error, HttpError):

            status = error.status_code
            message = str(error)
            code = error.code

        elif isinstance(error, (ValueError, TypeError)):

            status = 400
            message = "Invalid request parameter"
            code = "INVALID_PARAMETER"

        else:

            logger.exception(
                "Unhandled exception request=%s",
                request.request_id
            )

            status = 500
            message = "Internal server error"
            code = "INTERNAL_ERROR"

        return Response(
            status_code=status,
            headers={
                "X-Request-ID": request.request_id,
                "Content-Type": "application/json"
            },
            body={
                "success": False,
                "error": {
                    "code": code,
                    "message": message
                },
                "requestId": request.request_id
            }
        )

    def handle(self, request: Request) -> Response:

        try:

            response = self._dispatch(request)

            request.state = RequestState.COMPLETED

            response.headers.setdefault(
                "Content-Type",
                "application/json"
            )

            return response

        except Exception as error:

            request.state = RequestState.FAILED

            return self.error_handler(request, error)


# ---------------------------------------------------------
# Demonstration and Tests
# ---------------------------------------------------------

def run_tests(app: Application):

    tests = [
        (
            "GET",
            "/api/users",
            {},
            {},
            200
        ),
        (
            "POST",
            "/api/users",
            {},
            {
                "name": "Atul Pandey",
                "email": "atul@example.com"
            },
            201
        ),
        (
            "GET",
            "/api/users/1",
            {},
            {},
            200
        ),
        (
            "POST",
            "/api/users",
            {},
            {
                "name": "",
                "email": "invalid"
            },
            400
        ),
        (
            "GET",
            "/api/users/999",
            {},
            {},
            404
        ),
        (
            "GET",
            "/api/admin/dashboard",
            {},
            {},
            401
        ),
        (
            "GET",
            "/api/admin/dashboard",
            {
                "Authorization": "Bearer demo-admin-token"
            },
            {},
            200
        ),
        (
            "DELETE",
            "/api/users/1",
            {},
            {},
            200
        ),
        (
            "DELETE",
            "/api/users/1",
            {},
            {},
            404
        )
    ]

    for method, path, headers, body, expected in tests:

        request = Request(
            method=method,
            path=path,
            headers=headers,
            body=body
        )

        response = app.handle(request)

        assert response.status_code == expected, (
            f"{method} {path}: expected {expected}, "
            f"received {response.status_code}"
        )

        print(
            f"{method:6} {path:30} "
            f"{response.status_code} "
            f"{json.dumps(response.body)}"
        )

    print("\nAll integration tests passed.")


def main():

    app = Application()

    app.use(request_id_middleware)
    app.use(logging_middleware)
    app.use(security_middleware)
    app.use(authentication_middleware)

    run_tests(app)


if __name__ == "__main__":
    main()
