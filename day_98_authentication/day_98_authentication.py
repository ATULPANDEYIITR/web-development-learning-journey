#!/usr/bin/env python3
"""
Authentication System
Registration, login, password hashing, sessions, and secure cookies.

Python standard library only.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import secrets
import time
import unittest

from dataclasses import dataclass, field
from enum import Enum
from http.cookies import SimpleCookie
from typing import Optional


# ============================================================
# Configuration
# ============================================================

PBKDF2_ITERATIONS = 600_000
SALT_LENGTH = 16
SESSION_LIFETIME = 1800
COOKIE_NAME = "session_id"


# ============================================================
# Domain exceptions
# ============================================================

class AuthenticationError(Exception):
    pass


class ValidationError(Exception):
    pass


class AccountExistsError(AuthenticationError):
    pass


class AccountNotFoundError(AuthenticationError):
    pass


class InvalidCredentialsError(AuthenticationError):
    pass


class SessionExpiredError(AuthenticationError):
    pass


# ============================================================
# Account state
# ============================================================

class AccountStatus(Enum):
    ACTIVE = "active"
    LOCKED = "locked"
    DISABLED = "disabled"


@dataclass
class User:
    user_id: str
    email: str
    password_hash: str
    created_at: float
    status: AccountStatus = AccountStatus.ACTIVE
    failed_attempts: int = 0
    locked_until: float = 0.0


@dataclass
class Session:
    session_id_hash: str
    user_id: str
    created_at: float
    expires_at: float
    last_accessed: float
    revoked: bool = False


# ============================================================
# Input validation
# ============================================================

class Validator:

    @staticmethod
    def normalize_email(email: str) -> str:
        if not isinstance(email, str):
            raise ValidationError("Email must be text.")

        email = email.strip().lower()

        if len(email) > 254 or "@" not in email:
            raise ValidationError("Invalid email address.")

        local, separator, domain = email.partition("@")

        if not separator or not local or not domain:
            raise ValidationError("Invalid email address.")

        if any(character.isspace() for character in email):
            raise ValidationError("Email cannot contain whitespace.")

        if "." not in domain:
            raise ValidationError("Invalid email domain.")

        return email

    @staticmethod
    def validate_password(password: str) -> None:
        if not isinstance(password, str):
            raise ValidationError("Password must be text.")

        if len(password) < 12:
            raise ValidationError(
                "Password must contain at least 12 characters."
            )

        if len(password) > 1024:
            raise ValidationError("Password is too long.")

        if "\x00" in password:
            raise ValidationError("Invalid password character.")


# ============================================================
# Password hashing
# ============================================================

class PasswordHasher:

    @staticmethod
    def hash_password(password: str) -> str:
        Validator.validate_password(password)

        salt = secrets.token_bytes(SALT_LENGTH)

        derived_key = hashlib.pbkdf2_hmac(
            "sha256",
            password.encode("utf-8"),
            salt,
            PBKDF2_ITERATIONS,
            dklen=32
        )

        return "$".join([
            "pbkdf2_sha256",
            str(PBKDF2_ITERATIONS),
            base64.urlsafe_b64encode(salt).decode(),
            base64.urlsafe_b64encode(derived_key).decode()
        ])

    @staticmethod
    def verify_password(password: str, stored_hash: str) -> bool:
        try:
            algorithm, iterations, encoded_salt, encoded_key = (
                stored_hash.split("$")
            )

            if algorithm != "pbkdf2_sha256":
                return False

            rounds = int(iterations)

            if not 100_000 <= rounds <= 2_000_000:
                return False

            salt = base64.urlsafe_b64decode(encoded_salt)
            expected_key = base64.urlsafe_b64decode(encoded_key)

            if len(salt) != SALT_LENGTH or len(expected_key) != 32:
                return False

            actual_key = hashlib.pbkdf2_hmac(
                "sha256",
                password.encode("utf-8"),
                salt,
                rounds,
                dklen=32
            )

            return hmac.compare_digest(actual_key, expected_key)

        except (ValueError, TypeError, OverflowError):
            return False


# ============================================================
# Account repository
# ============================================================

class UserRepository:

    def __init__(self):
        self.users: dict[str, User] = {}
        self.email_index: dict[str, str] = {}

    def create(self, email: str, password_hash: str) -> User:
        if email in self.email_index:
            raise AccountExistsError("Account already exists.")

        user = User(
            user_id=secrets.token_hex(16),
            email=email,
            password_hash=password_hash,
            created_at=time.time()
        )

        self.users[user.user_id] = user
        self.email_index[email] = user.user_id

        return user

    def find_by_email(self, email: str) -> Optional[User]:
        user_id = self.email_index.get(email)

        if user_id is None:
            return None

        return self.users[user_id]

    def find_by_id(self, user_id: str) -> Optional[User]:
        return self.users.get(user_id)


# ============================================================
# Session management
# ============================================================

class SessionManager:

    def __init__(self, lifetime: int = SESSION_LIFETIME):
        if lifetime <= 0:
            raise ValueError("Session lifetime must be positive.")

        self.lifetime = lifetime
        self.sessions: dict[str, Session] = {}

    @staticmethod
    def hash_token(token: str) -> str:
        return hashlib.sha256(token.encode("utf-8")).hexdigest()

    def create_session(self, user_id: str) -> tuple[str, Session]:
        token = secrets.token_urlsafe(32)
        now = time.time()

        session_hash = self.hash_token(token)

        session = Session(
            session_id_hash=session_hash,
            user_id=user_id,
            created_at=now,
            expires_at=now + self.lifetime,
            last_accessed=now
        )

        self.sessions[session_hash] = session

        return token, session

    def validate_session(self, token: str) -> Session:
        if not isinstance(token, str) or not token:
            raise AuthenticationError("Invalid session.")

        if len(token) > 256:
            raise AuthenticationError("Invalid session.")

        session_hash = self.hash_token(token)
        session = self.sessions.get(session_hash)

        if session is None or session.revoked:
            raise AuthenticationError("Invalid session.")

        now = time.time()

        if now >= session.expires_at:
            session.revoked = True
            raise SessionExpiredError("Session expired.")

        session.last_accessed = now

        return session

    def revoke_session(self, token: str) -> bool:
        session_hash = self.hash_token(token)
        session = self.sessions.get(session_hash)

        if session is None or session.revoked:
            return False

        session.revoked = True
        return True

    def revoke_user_sessions(self, user_id: str) -> int:
        count = 0

        for session in self.sessions.values():
            if session.user_id == user_id and not session.revoked:
                session.revoked = True
                count += 1

        return count

    def cleanup(self) -> int:
        now = time.time()

        expired = [
            key for key, session in self.sessions.items()
            if session.revoked or now >= session.expires_at
        ]

        for key in expired:
            del self.sessions[key]

        return len(expired)


# ============================================================
# Cookie handling
# ============================================================

class CookieManager:

    @staticmethod
    def create_cookie(token: str, max_age: int) -> str:
        cookie = SimpleCookie()
        cookie[COOKIE_NAME] = token

        cookie[COOKIE_NAME]["httponly"] = True
        cookie[COOKIE_NAME]["secure"] = True
        cookie[COOKIE_NAME]["samesite"] = "Strict"
        cookie[COOKIE_NAME]["path"] = "/"
        cookie[COOKIE_NAME]["max-age"] = str(max_age)

        return cookie.output(header="").strip()

    @staticmethod
    def clear_cookie() -> str:
        cookie = SimpleCookie()
        cookie[COOKIE_NAME] = ""

        cookie[COOKIE_NAME]["httponly"] = True
        cookie[COOKIE_NAME]["secure"] = True
        cookie[COOKIE_NAME]["samesite"] = "Strict"
        cookie[COOKIE_NAME]["path"] = "/"
        cookie[COOKIE_NAME]["max-age"] = "0"

        return cookie.output(header="").strip()

    @staticmethod
    def extract_token(cookie_header: str) -> Optional[str]:
        if not isinstance(cookie_header, str):
            return None

        if len(cookie_header) > 8192:
            return None

        try:
            cookie = SimpleCookie()
            cookie.load(cookie_header)

            morsel = cookie.get(COOKIE_NAME)

            return morsel.value if morsel else None

        except Exception:
            return None


# ============================================================
# Authentication service
# ============================================================

class AuthenticationService:

    MAX_FAILED_ATTEMPTS = 5
    LOCK_DURATION = 300

    def __init__(self):
        self.users = UserRepository()
        self.sessions = SessionManager()
        self.hasher = PasswordHasher()

        # A fixed dummy hash reduces account-enumeration timing differences.
        self.dummy_hash = self.hasher.hash_password(
            "DummyPasswordForTimingProtection123!"
        )

    def register(self, email: str, password: str) -> User:
        normalized_email = Validator.normalize_email(email)
        Validator.validate_password(password)

        password_hash = self.hasher.hash_password(password)

        return self.users.create(
            normalized_email,
            password_hash
        )

    def login(self, email: str, password: str) -> tuple[str, Session]:
        normalized_email = Validator.normalize_email(email)

        if not isinstance(password, str):
            raise InvalidCredentialsError("Invalid credentials.")

        user = self.users.find_by_email(normalized_email)

        if user is None:
            self.hasher.verify_password(password, self.dummy_hash)
            raise InvalidCredentialsError("Invalid credentials.")

        if user.status != AccountStatus.ACTIVE:
            raise AuthenticationError("Account unavailable.")

        now = time.time()

        if now < user.locked_until:
            raise AuthenticationError("Account temporarily locked.")

        if not self.hasher.verify_password(
            password,
            user.password_hash
        ):
            user.failed_attempts += 1

            if user.failed_attempts >= self.MAX_FAILED_ATTEMPTS:
                user.locked_until = now + self.LOCK_DURATION
                user.failed_attempts = 0

            raise InvalidCredentialsError("Invalid credentials.")

        user.failed_attempts = 0
        user.locked_until = 0

        # Successful authentication always creates a new session.
        return self.sessions.create_session(user.user_id)

    def authenticate(self, token: str) -> User:
        session = self.sessions.validate_session(token)

        user = self.users.find_by_id(session.user_id)

        if user is None or user.status != AccountStatus.ACTIVE:
            self.sessions.revoke_session(token)
            raise AuthenticationError("Account unavailable.")

        return user

    def logout(self, token: str) -> bool:
        return self.sessions.revoke_session(token)

    def change_password(
        self,
        token: str,
        current_password: str,
        new_password: str
    ) -> None:
        user = self.authenticate(token)

        if not self.hasher.verify_password(
            current_password,
            user.password_hash
        ):
            raise InvalidCredentialsError("Invalid current password.")

        Validator.validate_password(new_password)

        user.password_hash = self.hasher.hash_password(new_password)

        # Revoke every session, including the current session.
        self.sessions.revoke_user_sessions(user.user_id)

    def disable_account(self, user_id: str) -> None:
        user = self.users.find_by_id(user_id)

        if user is None:
            raise AccountNotFoundError("Account not found.")

        user.status = AccountStatus.DISABLED
        self.sessions.revoke_user_sessions(user_id)


# ============================================================
# Demonstration and automated tests
# ============================================================

class AuthenticationTests(unittest.TestCase):

    def setUp(self):
        self.auth = AuthenticationService()
        self.user = self.auth.register(
            "developer@example.com",
            "StrongPassword123!"
        )

    def test_registration(self):
        self.assertEqual(self.user.email, "developer@example.com")

    def test_duplicate_registration(self):
        with self.assertRaises(AccountExistsError):
            self.auth.register(
                "developer@example.com",
                "AnotherStrongPassword123!"
            )

    def test_password_not_stored_as_plaintext(self):
        self.assertNotEqual(
            self.user.password_hash,
            "StrongPassword123!"
        )

    def test_password_verification(self):
        self.assertTrue(
            self.auth.hasher.verify_password(
                "StrongPassword123!",
                self.user.password_hash
            )
        )

    def test_wrong_password(self):
        with self.assertRaises(InvalidCredentialsError):
            self.auth.login(
                "developer@example.com",
                "WrongPassword123!"
            )

    def test_successful_login(self):
        token, session = self.auth.login(
            "developer@example.com",
            "StrongPassword123!"
        )

        authenticated = self.auth.authenticate(token)

        self.assertEqual(authenticated.user_id, self.user.user_id)
        self.assertEqual(session.user_id, self.user.user_id)

    def test_logout(self):
        token, _ = self.auth.login(
            "developer@example.com",
            "StrongPassword123!"
        )

        self.assertTrue(self.auth.logout(token))

        with self.assertRaises(AuthenticationError):
            self.auth.authenticate(token)

    def test_password_change_revokes_sessions(self):
        token, _ = self.auth.login(
            "developer@example.com",
            "StrongPassword123!"
        )

        self.auth.change_password(
            token,
            "StrongPassword123!",
            "DifferentStrongPassword456!"
        )

        with self.assertRaises(AuthenticationError):
            self.auth.authenticate(token)

    def test_cookie_creation(self):
        token, _ = self.auth.login(
            "developer@example.com",
            "StrongPassword123!"
        )

        header = CookieManager.create_cookie(
            token,
            SESSION_LIFETIME
        )

        self.assertIn("HttpOnly", header)
        self.assertIn("Secure", header)

        self.assertEqual(
            CookieManager.extract_token(header),
            token
        )


def demonstration():
    print("\nAUTHENTICATION SYSTEM")
    print("=" * 50)

    auth = AuthenticationService()

    user = auth.register(
        "admin@example.com",
        "EnterprisePassword123!"
    )

    print("Registration: successful")
    print("User ID:", user.user_id)
    print("Stored password hash:", user.password_hash[:35] + "...")

    token, session = auth.login(
        "admin@example.com",
        "EnterprisePassword123!"
    )

    print("\nLogin: successful")
    print("Session expiry:", time.ctime(session.expires_at))

    cookie = CookieManager.create_cookie(
        token,
        SESSION_LIFETIME
    )

    print("Cookie:", cookie)

    authenticated_user = auth.authenticate(token)

    print("\nAuthenticated account:", authenticated_user.email)

    auth.logout(token)

    print("Logout: successful")

    try:
        auth.authenticate(token)
    except AuthenticationError:
        print("Post-logout authentication: rejected")

    print("\nAutomated tests")
    unittest.main(argv=["authentication.py"], exit=False, verbosity=2)


if __name__ == "__main__":
    demonstration()
