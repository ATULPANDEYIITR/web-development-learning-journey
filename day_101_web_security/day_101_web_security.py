#!/usr/bin/env python3
"""
Web Security Laboratory
Demonstrates XSS, CSRF, SQL Injection, CORS, Clickjacking,
Content Security Policy, and HTTP security headers.

Runtime: Python 3.10+
Dependencies: Python standard library only.
"""

from __future__ import annotations

import hashlib
import hmac
import html
import json
import logging
import secrets
import sqlite3
import unittest

from dataclasses import dataclass, field
from enum import Enum
from http.cookies import SimpleCookie
from typing import Any
from urllib.parse import urlparse


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)

logger = logging.getLogger("web_security")


# ============================================================
# Configuration
# ============================================================

class SecurityError(Exception):
    """Base exception for security policy violations."""


class ValidationError(SecurityError):
    pass


class AuthorizationError(SecurityError):
    pass


class OriginError(SecurityError):
    pass


class AttackType(Enum):
    XSS = "Cross-Site Scripting"
    CSRF = "Cross-Site Request Forgery"
    SQL_INJECTION = "SQL Injection"
    CORS = "Cross-Origin Resource Sharing"
    CLICKJACKING = "Clickjacking"
    SECURITY_HEADERS = "Security Headers"


@dataclass(frozen=True)
class SecurityConfig:
    allowed_origins: frozenset[str] = frozenset({
        "https://app.example.com",
        "https://admin.example.com"
    })
    maximum_input_length: int = 2000
    session_timeout_seconds: int = 1800
    minimum_password_length: int = 12


@dataclass
class SecurityEvent:
    attack_type: AttackType
    description: str
    blocked: bool
    details: dict[str, Any] = field(default_factory=dict)


# ============================================================
# Input Validation
# ============================================================

class InputValidator:

    @staticmethod
    def validate_text(value: str, maximum: int = 2000) -> str:
        if not isinstance(value, str):
            raise ValidationError("Input must be a string.")

        if len(value) > maximum:
            raise ValidationError("Input exceeds maximum length.")

        if "\x00" in value:
            raise ValidationError("Null bytes are prohibited.")

        return value

    @staticmethod
    def validate_identifier(value: str) -> int:
        if not isinstance(value, str) or not value.isdecimal():
            raise ValidationError("Invalid numeric identifier.")

        number = int(value)

        if number <= 0 or number > 2**63 - 1:
            raise ValidationError("Identifier outside permitted range.")

        return number

    @staticmethod
    def validate_origin(origin: str) -> str:
        if not isinstance(origin, str) or len(origin) > 2048:
            raise OriginError("Invalid origin.")

        parsed = urlparse(origin)

        if (
            parsed.scheme != "https"
            or not parsed.hostname
            or parsed.username is not None
            or parsed.password is not None
            or parsed.path not in ("", "/")
            or parsed.query
            or parsed.fragment
        ):
            raise OriginError("Origin must be a valid HTTPS origin.")

        return f"https://{parsed.netloc}".lower()


# ============================================================
# Cross-Site Scripting (XSS)
# ============================================================

class XSSProtection:

    @staticmethod
    def escape_html(value: str) -> str:
        value = InputValidator.validate_text(value)
        return html.escape(value, quote=True)

    @staticmethod
    def render_comment(username: str, comment: str) -> str:
        safe_username = XSSProtection.escape_html(username)
        safe_comment = XSSProtection.escape_html(comment)

        return (
            f"<article>"
            f"<strong>{safe_username}</strong>"
            f"<p>{safe_comment}</p>"
            f"</article>"
        )

    @staticmethod
    def validate_url(value: str) -> str:
        value = InputValidator.validate_text(value, 2048)
        parsed = urlparse(value)

        if parsed.scheme not in ("https", "http"):
            raise ValidationError("Unsupported URL scheme.")

        if not parsed.netloc:
            raise ValidationError("URL requires a hostname.")

        if parsed.username or parsed.password:
            raise ValidationError("URL credentials are prohibited.")

        return html.escape(value, quote=True)


# ============================================================
# Cross-Site Request Forgery (CSRF)
# ============================================================

@dataclass
class Session:
    session_id: str
    csrf_token: str
    created_at: int
    user_id: int


class CSRFProtection:

    def __init__(self, timeout: int = 1800):
        self.timeout = timeout
        self.sessions: dict[str, Session] = {}

    def create_session(self, user_id: int) -> Session:
        if user_id <= 0:
            raise ValidationError("Invalid user ID.")

        session = Session(
            session_id=secrets.token_urlsafe(32),
            csrf_token=secrets.token_urlsafe(32),
            created_at=__import__("time").time_ns() // 1_000_000_000,
            user_id=user_id
        )

        self.sessions[session.session_id] = session
        return session

    def verify_request(
        self,
        session_id: str,
        supplied_token: str,
        current_time: int | None = None
    ) -> bool:

        session = self.sessions.get(session_id)

        if session is None:
            raise AuthorizationError("Unknown session.")

        now = (
            current_time
            if current_time is not None
            else __import__("time").time_ns() // 1_000_000_000
        )

        if now < session.created_at:
            raise AuthorizationError("Invalid session time.")

        if now - session.created_at > self.timeout:
            del self.sessions[session_id]
            raise AuthorizationError("Session expired.")

        if not isinstance(supplied_token, str):
            raise AuthorizationError("Missing CSRF token.")

        if not hmac.compare_digest(
            session.csrf_token,
            supplied_token
        ):
            raise AuthorizationError("CSRF validation failed.")

        return True


# ============================================================
# SQL Injection Protection
# ============================================================

class UserRepository:

    def __init__(self):
        self.connection = sqlite3.connect(":memory:")
        self.connection.row_factory = sqlite3.Row

        self.connection.execute("""
            CREATE TABLE users (
                id INTEGER PRIMARY KEY,
                username TEXT NOT NULL UNIQUE,
                email TEXT NOT NULL,
                active INTEGER NOT NULL DEFAULT 1
                    CHECK (active IN (0, 1))
            )
        """)

        self.connection.executemany(
            """
            INSERT INTO users (id, username, email)
            VALUES (?, ?, ?)
            """,
            [
                (1, "alice", "alice@example.com"),
                (2, "bob", "bob@example.com"),
                (3, "charlie", "charlie@example.com")
            ]
        )

        self.connection.commit()

    def find_user(self, username: str) -> dict[str, Any] | None:
        username = InputValidator.validate_text(username, 100)

        # Values are parameters, never concatenated into SQL.
        cursor = self.connection.execute(
            """
            SELECT id, username, email, active
            FROM users
            WHERE username = ?
            """,
            (username,)
        )

        result = cursor.fetchone()
        return dict(result) if result else None

    def get_user_by_id(self, user_id: str) -> dict[str, Any] | None:
        identifier = InputValidator.validate_identifier(user_id)

        cursor = self.connection.execute(
            """
            SELECT id, username, email, active
            FROM users
            WHERE id = ?
            """,
            (identifier,)
        )

        result = cursor.fetchone()
        return dict(result) if result else None

    def close(self) -> None:
        self.connection.close()


# ============================================================
# Cross-Origin Resource Sharing (CORS)
# ============================================================

class CORSProtection:

    def __init__(self, allowed_origins: frozenset[str]):
        self.allowed_origins = allowed_origins

    def evaluate(self, origin: str) -> dict[str, str]:
        normalized = InputValidator.validate_origin(origin)

        if normalized not in self.allowed_origins:
            raise OriginError("Origin is not authorized.")

        return {
            "Access-Control-Allow-Origin": normalized,
            "Access-Control-Allow-Methods": "GET, POST, PUT, DELETE",
            "Access-Control-Allow-Headers": "Content-Type, X-CSRF-Token",
            "Access-Control-Allow-Credentials": "true",
            "Access-Control-Max-Age": "600",
            "Vary": "Origin"
        }

    @staticmethod
    def validate_preflight_method(method: str) -> None:
        permitted = {"GET", "POST", "PUT", "DELETE"}

        if method.upper() not in permitted:
            raise OriginError("Requested method is not permitted.")


# ============================================================
# Clickjacking Protection
# ============================================================

class ClickjackingProtection:

    @staticmethod
    def get_headers() -> dict[str, str]:
        return {
            "X-Frame-Options": "DENY",
            "Content-Security-Policy": "frame-ancestors 'none'"
        }


# ============================================================
# HTTP Security Headers
# ============================================================

class SecurityHeaders:

    @staticmethod
    def build() -> dict[str, str]:
        return {
            "Strict-Transport-Security":
                "max-age=31536000; includeSubDomains",
            "Content-Security-Policy":
                "default-src 'self'; "
                "script-src 'self'; "
                "style-src 'self'; "
                "img-src 'self' data:; "
                "object-src 'none'; "
                "base-uri 'self'; "
                "form-action 'self'; "
                "frame-ancestors 'none'",
            "X-Content-Type-Options": "nosniff",
            "Referrer-Policy": "strict-origin-when-cross-origin",
            "Permissions-Policy":
                "camera=(), microphone=(), geolocation=()",
            "Cross-Origin-Opener-Policy": "same-origin",
            "Cross-Origin-Resource-Policy": "same-origin",
            "X-Frame-Options": "DENY",
            "Cache-Control": "no-store",
            "X-Permitted-Cross-Domain-Policies": "none"
        }


# ============================================================
# Central Security Engine
# ============================================================

class WebSecurityEngine:

    def __init__(self, config: SecurityConfig):
        self.config = config

        self.xss = XSSProtection()
        self.csrf = CSRFProtection(config.session_timeout_seconds)
        self.sql = UserRepository()
        self.cors = CORSProtection(config.allowed_origins)

        self.events: list[SecurityEvent] = []

    def record(
        self,
        attack: AttackType,
        description: str,
        blocked: bool
    ) -> None:
        self.events.append(
            SecurityEvent(attack, description, blocked)
        )

    def process_comment(self, username: str, comment: str) -> str:
        result = self.xss.render_comment(username, comment)

        self.record(
            AttackType.XSS,
            "Comment rendered with HTML escaping.",
            True
        )

        return result

    def process_database_query(self, username: str):
        result = self.sql.find_user(username)

        self.record(
            AttackType.SQL_INJECTION,
            "Parameterized database query executed.",
            True
        )

        return result

    def process_csrf(
        self,
        session_id: str,
        token: str
    ) -> bool:
        result = self.csrf.verify_request(session_id, token)

        self.record(
            AttackType.CSRF,
            "CSRF token verified.",
            True
        )

        return result

    def process_cors(self, origin: str):
        result = self.cors.evaluate(origin)

        self.record(
            AttackType.CORS,
            "Origin matched explicit allowlist.",
            True
        )

        return result

    def get_response_headers(self) -> dict[str, str]:
        headers = SecurityHeaders.build()
        headers.update(ClickjackingProtection.get_headers())

        return headers

    def security_report(self) -> dict[str, Any]:
        return {
            "events": len(self.events),
            "blocked": sum(event.blocked for event in self.events),
            "security_controls": [
                attack.value for attack in AttackType
            ],
            "details": [
                {
                    "attack": event.attack_type.value,
                    "description": event.description,
                    "blocked": event.blocked
                }
                for event in self.events
            ]
        }

    def close(self) -> None:
        self.sql.close()


# ============================================================
# Executable Tests
# ============================================================

class WebSecurityTests(unittest.TestCase):

    def setUp(self):
        self.engine = WebSecurityEngine(SecurityConfig())

    def tearDown(self):
        self.engine.close()

    def test_xss_escape(self):
        result = self.engine.process_comment(
            "alice",
            "<script>alert(1)</script>"
        )

        self.assertNotIn("<script>", result)
        self.assertIn("&lt;script&gt;", result)

    def test_xss_attribute_escape(self):
        result = XSSProtection.escape_html('" onmouseover="alert(1)')
        self.assertIn("&quot;", result)

    def test_sql_injection(self):
        result = self.engine.process_database_query(
            "' OR '1'='1"
        )

        self.assertIsNone(result)

    def test_valid_sql_query(self):
        result = self.engine.process_database_query("alice")

        self.assertEqual(result["id"], 1)

    def test_csrf_valid_token(self):
        session = self.engine.csrf.create_session(1)

        self.assertTrue(
            self.engine.process_csrf(
                session.session_id,
                session.csrf_token
            )
        )

    def test_csrf_invalid_token(self):
        session = self.engine.csrf.create_session(1)

        with self.assertRaises(AuthorizationError):
            self.engine.process_csrf(
                session.session_id,
                "invalid-token"
            )

    def test_csrf_expiration(self):
        session = self.engine.csrf.create_session(1)

        with self.assertRaises(AuthorizationError):
            self.engine.csrf.verify_request(
                session.session_id,
                session.csrf_token,
                session.created_at + 1801
            )

    def test_cors_allowed_origin(self):
        headers = self.engine.process_cors(
            "https://app.example.com"
        )

        self.assertEqual(
            headers["Access-Control-Allow-Origin"],
            "https://app.example.com"
        )

    def test_cors_rejected_origin(self):
        with self.assertRaises(OriginError):
            self.engine.process_cors(
                "https://attacker.example"
            )

    def test_clickjacking_headers(self):
        headers = self.engine.get_response_headers()

        self.assertEqual(headers["X-Frame-Options"], "DENY")

    def test_security_headers(self):
        headers = self.engine.get_response_headers()

        self.assertIn("Content-Security-Policy", headers)
        self.assertIn("Strict-Transport-Security", headers)

    def test_input_validation(self):
        with self.assertRaises(ValidationError):
            InputValidator.validate_identifier("1 OR 1=1")

    def test_oversized_input(self):
        with self.assertRaises(ValidationError):
            InputValidator.validate_text("A" * 2001)

    def test_invalid_origin(self):
        with self.assertRaises(OriginError):
            InputValidator.validate_origin(
                "javascript:alert(1)"
            )


# ============================================================
# Demonstration
# ============================================================

def main() -> None:
    config = SecurityConfig()
    engine = WebSecurityEngine(config)

    try:
        print("\nWEB SECURITY LABORATORY")
        print("=" * 55)

        print("\n1. XSS PROTECTION")
        print(engine.process_comment(
            "alice",
            "<script>alert('XSS')</script>"
        ))

        print("\n2. SQL INJECTION PROTECTION")
        print(engine.process_database_query("alice"))

        print("\n3. CSRF PROTECTION")
        session = engine.csrf.create_session(101)

        print(
            "Valid CSRF request:",
            engine.process_csrf(
                session.session_id,
                session.csrf_token
            )
        )

        print("\n4. CORS POLICY")
        print(
            json.dumps(
                engine.process_cors(
                    "https://app.example.com"
                ),
                indent=2
            )
        )

        print("\n5. CLICKJACKING AND SECURITY HEADERS")
        print(
            json.dumps(
                engine.get_response_headers(),
                indent=2
            )
        )

        print("\n6. SECURITY EVENT REPORT")
        print(
            json.dumps(
                engine.security_report(),
                indent=2
            )
        )

    finally:
        engine.close()


if __name__ == "__main__":
    main()
    unittest.main(argv=["web_security.py"], exit=False)
