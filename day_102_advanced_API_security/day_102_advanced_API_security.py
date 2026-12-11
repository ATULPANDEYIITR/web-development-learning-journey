#!/usr/bin/env python3
"""
Advanced API Security Engine
Python 3.10+

Implements:
- Sliding-window rate limiting
- API key authentication using HMAC and constant-time comparison
- Input validation and sanitization
- Secret management and rotation
- Request replay protection
- Idempotency
- API abuse detection
- IP and identity blocking
- Security audit logging
- Automated security tests

Standard-library only.
"""

from __future__ import annotations

import hashlib
import hmac
import json
import logging
import os
import re
import secrets
import threading
import time
import unittest

from collections import defaultdict, deque
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
from typing import Any


# ---------------------------------------------------------
# Configuration
# ---------------------------------------------------------

@dataclass(frozen=True)
class SecurityConfig:
    requests_per_minute: int = 10
    burst_limit: int = 5
    max_body_bytes: int = 16_384
    max_string_length: int = 256
    max_object_fields: int = 30
    timestamp_tolerance: int = 300
    abuse_threshold: int = 5
    block_duration: int = 300
    audit_file: str = "api_security_audit.jsonl"

    def __post_init__(self):
        if self.requests_per_minute < 1:
            raise ValueError("Rate limit must be positive")
        if self.burst_limit < 1:
            raise ValueError("Burst limit must be positive")
        if self.max_body_bytes < 1:
            raise ValueError("Body limit must be positive")
        if self.timestamp_tolerance < 1:
            raise ValueError("Timestamp tolerance must be positive")


class RequestStatus(Enum):
    ALLOWED = "allowed"
    UNAUTHORIZED = "unauthorized"
    RATE_LIMITED = "rate_limited"
    INVALID_INPUT = "invalid_input"
    FORBIDDEN = "forbidden"
    REPLAYED = "replayed"
    ABUSE_BLOCKED = "abuse_blocked"
    INTERNAL_ERROR = "internal_error"


@dataclass(frozen=True)
class APIPrincipal:
    client_id: str
    secret: bytes
    scopes: frozenset[str]
    active: bool = True


@dataclass
class APIRequest:
    api_key: str
    timestamp: int
    nonce: str
    method: str
    path: str
    body: bytes
    signature: str
    client_ip: str
    idempotency_key: str | None = None


@dataclass
class APIResponse:
    status_code: int
    status: RequestStatus
    message: str
    data: dict[str, Any] = field(default_factory=dict)


# ---------------------------------------------------------
# Structured security logging
# ---------------------------------------------------------

class SecurityAudit:
    def __init__(self, filename: str):
        self.filename = Path(filename)
        self.lock = threading.Lock()

        self.logger = logging.getLogger("api_security")
        self.logger.setLevel(logging.INFO)
        self.logger.propagate = False

        if not self.logger.handlers:
            handler = logging.StreamHandler()
            handler.setFormatter(logging.Formatter("%(message)s"))
            self.logger.addHandler(handler)

    def record(self, event: str, client_id: str, detail: str):
        entry = {
            "timestamp": int(time.time()),
            "event": event,
            "client_id": client_id,
            "detail": detail,
        }

        serialized = json.dumps(entry, separators=(",", ":"))

        with self.lock:
            self.logger.info(serialized)

            try:
                with self.filename.open("a", encoding="utf-8") as file:
                    file.write(serialized + "\n")
            except OSError as exc:
                self.logger.error(
                    json.dumps({"audit_write_error": type(exc).__name__})
                )


# ---------------------------------------------------------
# Secret management
# ---------------------------------------------------------

class SecretVault:
    def __init__(self):
        self._principals: dict[str, APIPrincipal] = {}
        self._lock = threading.RLock()

    def register(
        self,
        client_id: str,
        secret: bytes,
        scopes: set[str],
    ) -> None:
        if not re.fullmatch(r"[a-zA-Z0-9_-]{3,64}", client_id):
            raise ValueError("Invalid client identifier")

        if len(secret) < 32:
            raise ValueError("Secret must contain at least 32 bytes")

        if not scopes:
            raise ValueError("At least one scope is required")

        with self._lock:
            if client_id in self._principals:
                raise ValueError("Client already exists")

            self._principals[client_id] = APIPrincipal(
                client_id=client_id,
                secret=secret,
                scopes=frozenset(scopes),
            )

    def get(self, client_id: str) -> APIPrincipal | None:
        with self._lock:
            return self._principals.get(client_id)

    def rotate(self, client_id: str, new_secret: bytes):
        if len(new_secret) < 32:
            raise ValueError("New secret is too short")

        with self._lock:
            principal = self._principals.get(client_id)

            if principal is None:
                raise KeyError("Unknown client")

            self._principals[client_id] = APIPrincipal(
                client_id,
                new_secret,
                principal.scopes,
                principal.active,
            )

    def revoke(self, client_id: str):
        with self._lock:
            principal = self._principals.get(client_id)

            if principal is None:
                raise KeyError("Unknown client")

            self._principals[client_id] = APIPrincipal(
                client_id,
                principal.secret,
                principal.scopes,
                False,
            )


# ---------------------------------------------------------
# Request signing
# ---------------------------------------------------------

class RequestSigner:
    @staticmethod
    def canonical_request(request: APIRequest) -> bytes:
        body_hash = hashlib.sha256(request.body).hexdigest()

        canonical = "\n".join([
            request.method.upper(),
            request.path,
            str(request.timestamp),
            request.nonce,
            body_hash,
        ])

        return canonical.encode("utf-8")

    @staticmethod
    def sign(request: APIRequest, secret: bytes) -> str:
        return hmac.new(
            secret,
            RequestSigner.canonical_request(request),
            hashlib.sha256,
        ).hexdigest()

    @staticmethod
    def verify(request: APIRequest, secret: bytes) -> bool:
        expected = RequestSigner.sign(request, secret)

        return hmac.compare_digest(
            expected,
            request.signature,
        )


# ---------------------------------------------------------
# Sliding-window rate limiter
# ---------------------------------------------------------

class SlidingWindowRateLimiter:
    def __init__(self, limit: int, window_seconds: int = 60):
        self.limit = limit
        self.window = window_seconds
        self.requests = defaultdict(deque)
        self.lock = threading.Lock()

    def allow(self, identity: str, now: float | None = None) -> bool:
        now = time.time() if now is None else now

        with self.lock:
            queue = self.requests[identity]

            while queue and queue[0] <= now - self.window:
                queue.popleft()

            if len(queue) >= self.limit:
                return False

            queue.append(now)
            return True

    def cleanup(self, now: float | None = None):
        now = time.time() if now is None else now

        with self.lock:
            expired = []

            for identity, queue in self.requests.items():
                while queue and queue[0] <= now - self.window:
                    queue.popleft()

                if not queue:
                    expired.append(identity)

            for identity in expired:
                del self.requests[identity]


# ---------------------------------------------------------
# Replay protection
# ---------------------------------------------------------

class ReplayProtection:
    def __init__(self, ttl: int = 300):
        self.ttl = ttl
        self.nonces: dict[str, float] = {}
        self.lock = threading.Lock()

    def accept(self, identity: str, nonce: str, now: float) -> bool:
        key = f"{identity}:{nonce}"

        with self.lock:
            expired = [
                item for item, expiry in self.nonces.items()
                if expiry <= now
            ]

            for item in expired:
                del self.nonces[item]

            if key in self.nonces:
                return False

            self.nonces[key] = now + self.ttl
            return True


# ---------------------------------------------------------
# Input validation
# ---------------------------------------------------------

class InputValidator:
    EMAIL_PATTERN = re.compile(
        r"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,63}$"
    )

    def __init__(self, config: SecurityConfig):
        self.config = config

    def validate(self, body: bytes) -> dict[str, Any]:
        if len(body) > self.config.max_body_bytes:
            raise ValueError("Request body exceeds permitted size")

        try:
            payload = json.loads(body)
        except (json.JSONDecodeError, UnicodeDecodeError) as exc:
            raise ValueError("Malformed JSON") from exc

        if not isinstance(payload, dict):
            raise ValueError("JSON root must be an object")

        if len(payload) > self.config.max_object_fields:
            raise ValueError("Too many object fields")

        allowed = {"name", "email", "amount", "metadata"}

        if set(payload) - allowed:
            raise ValueError("Unexpected input fields")

        name = payload.get("name")
        email = payload.get("email")
        amount = payload.get("amount")
        metadata = payload.get("metadata", {})

        if not isinstance(name, str) or not name.strip():
            raise ValueError("Name is required")

        if len(name) > self.config.max_string_length:
            raise ValueError("Name is too long")

        if not isinstance(email, str):
            raise ValueError("Email must be a string")

        if len(email) > 254 or not self.EMAIL_PATTERN.fullmatch(email):
            raise ValueError("Invalid email address")

        if (
            isinstance(amount, bool)
            or not isinstance(amount, (int, float))
            or not 0 < amount <= 1_000_000
        ):
            raise ValueError("Amount must be between 0 and 1000000")

        if not isinstance(metadata, dict):
            raise ValueError("Metadata must be an object")

        if len(metadata) > 10:
            raise ValueError("Metadata contains too many fields")

        for key, value in metadata.items():
            if (
                not isinstance(key, str)
                or not re.fullmatch(r"[a-zA-Z][a-zA-Z0-9_]{0,39}", key)
                or not isinstance(value, (str, int, float, bool))
                or isinstance(value, float) and not __import__("math").isfinite(value)
                or isinstance(value, str) and len(value) > 100
            ):
                raise ValueError("Invalid metadata field")

        return {
            "name": name.strip(),
            "email": email.lower(),
            "amount": amount,
            "metadata": metadata,
        }


# ---------------------------------------------------------
# Abuse detection
# ---------------------------------------------------------

class AbuseDetector:
    def __init__(self, threshold: int, block_duration: int):
        self.threshold = threshold
        self.block_duration = block_duration
        self.failures = defaultdict(int)
        self.blocked_until: dict[str, float] = {}
        self.lock = threading.Lock()

    def is_blocked(self, identity: str, now: float) -> bool:
        with self.lock:
            expiry = self.blocked_until.get(identity, 0)

            if expiry <= now:
                self.blocked_until.pop(identity, None)
                return False

            return True

    def record_failure(self, identity: str, now: float):
        with self.lock:
            self.failures[identity] += 1

            if self.failures[identity] >= self.threshold:
                self.blocked_until[identity] = now + self.block_duration
                self.failures[identity] = 0

    def record_success(self, identity: str):
        with self.lock:
            self.failures.pop(identity, None)


# ---------------------------------------------------------
# Idempotency
# ---------------------------------------------------------

class IdempotencyStore:
    def __init__(self):
        self.results: dict[str, tuple[str, dict[str, Any]]] = {}
        self.lock = threading.Lock()

    def execute(
        self,
        key: str,
        payload: dict[str, Any],
        operation,
    ) -> dict[str, Any]:

        fingerprint = hashlib.sha256(
            json.dumps(
                payload,
                sort_keys=True,
                separators=(",", ":"),
                allow_nan=False,
            ).encode()
        ).hexdigest()

        with self.lock:
            existing = self.results.get(key)

            if existing:
                old_fingerprint, result = existing

                if old_fingerprint != fingerprint:
                    raise ValueError(
                        "Idempotency key reused with different payload"
                    )

                return dict(result)

            result = operation(payload)
            self.results[key] = (fingerprint, result)

            return dict(result)


# ---------------------------------------------------------
# API Security Gateway
# ---------------------------------------------------------

class APISecurityGateway:
    def __init__(self, config: SecurityConfig):
        self.config = config
        self.vault = SecretVault()
        self.limiter = SlidingWindowRateLimiter(
            config.requests_per_minute
        )
        self.replay = ReplayProtection(
            config.timestamp_tolerance
        )
        self.validator = InputValidator(config)
        self.abuse = AbuseDetector(
            config.abuse_threshold,
            config.block_duration,
        )
        self.idempotency = IdempotencyStore()
        self.audit = SecurityAudit(config.audit_file)

        self.allowed_methods = {"POST"}
        self.allowed_paths = {"/api/v1/payments"}

    def process(self, request: APIRequest) -> APIResponse:
        now = time.time()
        identity = request.api_key
        client_ip = request.client_ip

        def reject(
            status_code: int,
            status: RequestStatus,
            message: str,
        ) -> APIResponse:
            self.audit.record(status.value, identity, message)
            return APIResponse(status_code, status, message)

        if self.abuse.is_blocked(identity, now):
            return reject(403, RequestStatus.ABUSE_BLOCKED, "Client blocked")

        if self.abuse.is_blocked(client_ip, now):
            return reject(403, RequestStatus.ABUSE_BLOCKED, "IP blocked")

        if not self.limiter.allow(identity, now):
            return reject(
                429,
                RequestStatus.RATE_LIMITED,
                "Client rate limit exceeded",
            )

        if not self.limiter.allow("ip:" + client_ip, now):
            return reject(
                429,
                RequestStatus.RATE_LIMITED,
                "IP rate limit exceeded",
            )

        principal = self.vault.get(identity)

        if principal is None or not principal.active:
            self.abuse.record_failure(identity, now)
            return reject(
                401,
                RequestStatus.UNAUTHORIZED,
                "Invalid credentials",
            )

        if request.method.upper() not in self.allowed_methods:
            return reject(
                405,
                RequestStatus.FORBIDDEN,
                "HTTP method not allowed",
            )

        if request.path not in self.allowed_paths:
            return reject(
                404,
                RequestStatus.FORBIDDEN,
                "Resource not available",
            )

        if abs(now - request.timestamp) > self.config.timestamp_tolerance:
            self.abuse.record_failure(identity, now)
            return reject(
                401,
                RequestStatus.UNAUTHORIZED,
                "Request timestamp expired",
            )

        if not re.fullmatch(r"[a-fA-F0-9]{64}", request.signature):
            self.abuse.record_failure(identity, now)
            return reject(
                401,
                RequestStatus.UNAUTHORIZED,
                "Invalid request signature",
            )

        if not RequestSigner.verify(request, principal.secret):
            self.abuse.record_failure(identity, now)
            return reject(
                401,
                RequestStatus.UNAUTHORIZED,
                "Invalid request signature",
            )

        if not re.fullmatch(r"[A-Za-z0-9_-]{16,64}", request.nonce):
            return reject(
                400,
                RequestStatus.INVALID_INPUT,
                "Invalid nonce",
            )

        if not self.replay.accept(identity, request.nonce, now):
            self.abuse.record_failure(identity, now)
            return reject(
                409,
                RequestStatus.REPLAYED,
                "Duplicate request nonce",
            )

        try:
            payload = self.validator.validate(request.body)

            if "payments:create" not in principal.scopes:
                return reject(
                    403,
                    RequestStatus.FORBIDDEN,
                    "Insufficient permissions",
                )

            if request.idempotency_key:
                if not re.fullmatch(
                    r"[A-Za-z0-9_-]{16,64}",
                    request.idempotency_key,
                ):
                    raise ValueError("Invalid idempotency key")

                result = self.idempotency.execute(
                    identity + ":" + request.idempotency_key,
                    payload,
                    self._create_payment,
                )
            else:
                result = self._create_payment(payload)

            self.abuse.record_success(identity)

            self.audit.record(
                "request_accepted",
                identity,
                "Payment operation completed",
            )

            return APIResponse(
                200,
                RequestStatus.ALLOWED,
                "Request accepted",
                result,
            )

        except ValueError as exc:
            return reject(
                400,
                RequestStatus.INVALID_INPUT,
                str(exc),
            )

        except Exception:
            return reject(
                500,
                RequestStatus.INTERNAL_ERROR,
                "Internal processing failure",
            )

    @staticmethod
    def _create_payment(payload: dict[str, Any]) -> dict[str, Any]:
        payment_id = "pay_" + secrets.token_hex(8)

        return {
            "payment_id": payment_id,
            "amount": payload["amount"],
            "currency": "INR",
            "state": "accepted",
        }


# ---------------------------------------------------------
# Demonstration and tests
# ---------------------------------------------------------

class SecurityTests(unittest.TestCase):
    def setUp(self):
        self.config = SecurityConfig(
            requests_per_minute=100,
            abuse_threshold=10,
            audit_file="test_security_audit.jsonl",
        )
        self.gateway = APISecurityGateway(self.config)
        self.secret = secrets.token_bytes(32)

        self.gateway.vault.register(
            "payment-client",
            self.secret,
            {"payments:create"},
        )

    def make_request(self, nonce: str | None = None):
        body = json.dumps({
            "name": "Atul",
            "email": "atul@example.com",
            "amount": 1500,
            "metadata": {"source": "web"},
        }).encode()

        request = APIRequest(
            api_key="payment-client",
            timestamp=int(time.time()),
            nonce=nonce or secrets.token_hex(16),
            method="POST",
            path="/api/v1/payments",
            body=body,
            signature="",
            client_ip="192.0.2.10",
            idempotency_key="payment-request-0001",
        )

        request.signature = RequestSigner.sign(
            request,
            self.secret,
        )

        return request

    def test_successful_request(self):
        response = self.gateway.process(self.make_request())
        self.assertEqual(response.status_code, 200)

    def test_replay_rejected(self):
        request = self.make_request()
        self.gateway.process(request)
        response = self.gateway.process(request)

        self.assertEqual(response.status, RequestStatus.REPLAYED)

    def test_tampered_body_rejected(self):
        request = self.make_request()
        request.body = b'{"amount":999999}'
        response = self.gateway.process(request)

        self.assertEqual(response.status_code, 401)

    def test_idempotent_result(self):
        request1 = self.make_request()
        response1 = self.gateway.process(request1)

        request2 = self.make_request()
        response2 = self.gateway.process(request2)

        self.assertEqual(
            response1.data["payment_id"],
            response2.data["payment_id"],
        )

    def test_rate_limiter(self):
        limiter = SlidingWindowRateLimiter(2)

        self.assertTrue(limiter.allow("client", 100))
        self.assertTrue(limiter.allow("client", 101))
        self.assertFalse(limiter.allow("client", 102))
        self.assertTrue(limiter.allow("client", 161))

    def test_secret_rotation(self):
        new_secret = secrets.token_bytes(32)
        self.gateway.vault.rotate("payment-client", new_secret)

        request = self.make_request()
        request.signature = RequestSigner.sign(
            request,
            self.secret,
        )

        response = self.gateway.process(request)
        self.assertEqual(response.status_code, 401)


def main():
    gateway = APISecurityGateway(SecurityConfig())

    secret = secrets.token_bytes(32)

    gateway.vault.register(
        "enterprise-payment-service",
        secret,
        {"payments:create"},
    )

    body = json.dumps({
        "name": "Enterprise Customer",
        "email": "customer@example.com",
        "amount": 2500,
        "metadata": {"channel": "enterprise"},
    }).encode()

    request = APIRequest(
        api_key="enterprise-payment-service",
        timestamp=int(time.time()),
        nonce=secrets.token_hex(16),
        method="POST",
        path="/api/v1/payments",
        body=body,
        signature="",
        client_ip="192.0.2.20",
        idempotency_key="enterprise-payment-0001",
    )

    request.signature = RequestSigner.sign(request, secret)

    response = gateway.process(request)

    print(json.dumps({
        "status_code": response.status_code,
        "status": response.status.value,
        "message": response.message,
        "data": response.data,
    }, indent=2))

    print("\nRunning security tests...")
    unittest.main(argv=["api_security.py"], exit=False)


if __name__ == "__main__":
    main()
