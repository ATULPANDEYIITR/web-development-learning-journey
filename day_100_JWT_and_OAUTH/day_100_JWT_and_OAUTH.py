#!/usr/bin/env python3
"""
JWT AND OAUTH 2.0 SECURITY ARCHITECTURE

Implements:
- JWT creation and HS256 signature verification
- Access-token validation
- Short-lived access tokens
- Refresh-token rotation
- Refresh-token replay detection
- Token-family revocation
- OAuth 2.0 authorization-code flow
- PKCE S256 verification
- OAuth state validation
- Social login identity mapping
- Scope-based authorization
- Authentication and authorization failure handling

Python 3.10+
Standard library only.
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
from typing import Any


# ============================================================
# CONFIGURATION
# ============================================================

ISSUER = "https://identity.example.com"
ACCESS_TOKEN_TTL = 900
REFRESH_TOKEN_TTL = 604800
CLOCK_SKEW = 30
MAX_TOKEN_LENGTH = 16384


class SecurityError(Exception):
    """Base security exception."""


class InvalidToken(SecurityError):
    pass


class ExpiredToken(SecurityError):
    pass


class InvalidGrant(SecurityError):
    pass


class AuthorizationError(SecurityError):
    pass


class ReplayDetected(SecurityError):
    pass


# ============================================================
# ENUMERATIONS
# ============================================================

class OAuthGrantType(Enum):
    AUTHORIZATION_CODE = "authorization_code"
    REFRESH_TOKEN = "refresh_token"


class TokenStatus(Enum):
    ACTIVE = "active"
    REVOKED = "revoked"
    EXPIRED = "expired"


class ReviewProvider(Enum):
    GOOGLE = "google"
    GITHUB = "github"
    MICROSOFT = "microsoft"


# ============================================================
# BASE64URL UTILITIES
# ============================================================

def b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def b64url_decode(value: str) -> bytes:
    if not isinstance(value, str):
        raise InvalidToken("Invalid Base64URL value")

    if len(value) > MAX_TOKEN_LENGTH:
        raise InvalidToken("Encoded value exceeds maximum length")

    try:
        padding = "=" * (-len(value) % 4)
        return base64.b64decode(
            value + padding,
            altchars=b"-_",
            validate=True,
        )
    except Exception as exc:
        raise InvalidToken("Invalid Base64URL encoding") from exc


# ============================================================
# JWT ENGINE
# ============================================================

class JWTManager:
    """
    Implements compact JWT using HS256.

    The signing secret must be stored outside source control.
    Production deployments should use a dedicated key-management
    system and asymmetric signing where appropriate.
    """

    def __init__(self, secret: bytes, issuer: str = ISSUER):
        if len(secret) < 32:
            raise ValueError("HS256 secret must contain at least 32 bytes")

        self.secret = secret
        self.issuer = issuer

    def _sign(self, signing_input: bytes) -> bytes:
        return hmac.new(
            self.secret,
            signing_input,
            hashlib.sha256,
        ).digest()

    def create_access_token(
        self,
        subject: str,
        audience: str,
        scopes: set[str],
        additional_claims: dict[str, Any] | None = None,
    ) -> str:

        if not subject or not audience:
            raise ValueError("Subject and audience are required")

        now = int(time.time())

        header = {
            "alg": "HS256",
            "typ": "JWT",
        }

        payload = {
            "iss": self.issuer,
            "sub": subject,
            "aud": audience,
            "iat": now,
            "nbf": now,
            "exp": now + ACCESS_TOKEN_TTL,
            "jti": secrets.token_urlsafe(18),
            "scope": " ".join(sorted(scopes)),
        }

        if additional_claims:
            reserved = set(payload) | {"alg", "typ", "kid"}
            if reserved.intersection(additional_claims):
                raise ValueError("Reserved JWT claims cannot be overridden")

            payload.update(additional_claims)

        encoded_header = b64url_encode(
            json.dumps(header, separators=(",", ":")).encode()
        )

        encoded_payload = b64url_encode(
            json.dumps(payload, separators=(",", ":")).encode()
        )

        signing_input = (
            encoded_header + "." + encoded_payload
        ).encode("ascii")

        signature = b64url_encode(self._sign(signing_input))

        return (
            encoded_header
            + "."
            + encoded_payload
            + "."
            + signature
        )

    def verify_access_token(
        self,
        token: str,
        audience: str,
        required_scopes: set[str] | None = None,
    ) -> dict[str, Any]:

        if not isinstance(token, str) or len(token) > MAX_TOKEN_LENGTH:
            raise InvalidToken("Invalid token length")

        parts = token.split(".")

        if len(parts) != 3:
            raise InvalidToken("Malformed JWT")

        encoded_header, encoded_payload, encoded_signature = parts

        try:
            header = json.loads(b64url_decode(encoded_header))
            claims = json.loads(b64url_decode(encoded_payload))
        except (ValueError, UnicodeDecodeError) as exc:
            raise InvalidToken("Invalid JWT JSON") from exc

        if not isinstance(header, dict) or not isinstance(claims, dict):
            raise InvalidToken("JWT header and payload must be objects")

        # Never accept an algorithm selected by untrusted token input.
        if header.get("alg") != "HS256" or header.get("typ") != "JWT":
            raise InvalidToken("Unsupported JWT algorithm or type")

        signing_input = (
            encoded_header + "." + encoded_payload
        ).encode("ascii")

        expected_signature = self._sign(signing_input)
        supplied_signature = b64url_decode(encoded_signature)

        if not hmac.compare_digest(
            expected_signature,
            supplied_signature,
        ):
            raise InvalidToken("Invalid JWT signature")

        now = int(time.time())

        required_claims = {"iss", "sub", "aud", "iat", "nbf", "exp", "jti"}

        if not required_claims.issubset(claims):
            raise InvalidToken("Required JWT claims are missing")

        if claims["iss"] != self.issuer:
            raise InvalidToken("Invalid issuer")

        if claims["aud"] != audience:
            raise InvalidToken("Invalid audience")

        for name in ("iat", "nbf", "exp"):
            if isinstance(claims[name], bool) or not isinstance(claims[name], int):
                raise InvalidToken(f"Invalid {name} claim")

        if claims["iat"] > now + CLOCK_SKEW:
            raise InvalidToken("Token issued in the future")

        if claims["nbf"] > now + CLOCK_SKEW:
            raise InvalidToken("Token is not yet valid")

        if claims["exp"] <= now - CLOCK_SKEW:
            raise ExpiredToken("Access token has expired")

        if not isinstance(claims["sub"], str) or not claims["sub"]:
            raise InvalidToken("Invalid subject")

        if not isinstance(claims["jti"], str) or not claims["jti"]:
            raise InvalidToken("Invalid token identifier")

        scopes = set(claims.get("scope", "").split())

        if required_scopes and not required_scopes.issubset(scopes):
            raise AuthorizationError("Required scope is missing")

        return claims


# ============================================================
# REFRESH TOKEN MANAGEMENT
# ============================================================

@dataclass
class RefreshTokenRecord:
    token_hash: str
    family_id: str
    subject: str
    scopes: frozenset[str]
    expires_at: int
    status: TokenStatus = TokenStatus.ACTIVE
    replaced_by: str | None = None


class RefreshTokenManager:
    """
    Refresh tokens are opaque random credentials.

    Only their SHA-256 hashes are stored.
    Rotation invalidates the previous token.
    Reuse of an invalidated token revokes the entire family.
    """

    def __init__(self):
        self.records: dict[str, RefreshTokenRecord] = {}
        self.families: dict[str, set[str]] = {}

    @staticmethod
    def _hash(token: str) -> str:
        return hashlib.sha256(token.encode()).hexdigest()

    def issue(
        self,
        subject: str,
        scopes: set[str],
        family_id: str | None = None,
    ) -> str:

        if not subject:
            raise ValueError("Subject is required")

        family_id = family_id or secrets.token_urlsafe(18)

        token = secrets.token_urlsafe(48)
        token_hash = self._hash(token)

        record = RefreshTokenRecord(
            token_hash=token_hash,
            family_id=family_id,
            subject=subject,
            scopes=frozenset(scopes),
            expires_at=int(time.time()) + REFRESH_TOKEN_TTL,
        )

        self.records[token_hash] = record
        self.families.setdefault(family_id, set()).add(token_hash)

        return token

    def rotate(self, old_token: str) -> tuple[str, str, set[str]]:
        old_hash = self._hash(old_token)
        record = self.records.get(old_hash)

        if record is None:
            raise InvalidGrant("Unknown refresh token")

        if record.status != TokenStatus.ACTIVE:
            self.revoke_family(record.family_id)
            raise ReplayDetected("Refresh token reuse detected; family revoked")

        if record.expires_at <= int(time.time()):
            record.status = TokenStatus.EXPIRED
            raise ExpiredToken("Refresh token expired")

        new_token = secrets.token_urlsafe(48)
        new_hash = self._hash(new_token)

        record.status = TokenStatus.REVOKED
        record.replaced_by = new_hash

        replacement = RefreshTokenRecord(
            token_hash=new_hash,
            family_id=record.family_id,
            subject=record.subject,
            scopes=record.scopes,
            expires_at=int(time.time()) + REFRESH_TOKEN_TTL,
        )

        self.records[new_hash] = replacement
        self.families[record.family_id].add(new_hash)

        return new_token, record.subject, set(record.scopes)

    def revoke_family(self, family_id: str) -> None:
        for token_hash in self.families.get(family_id, set()):
            self.records[token_hash].status = TokenStatus.REVOKED

    def revoke(self, token: str) -> None:
        record = self.records.get(self._hash(token))

        if record:
            self.revoke_family(record.family_id)


# ============================================================
# OAUTH AUTHORIZATION SERVER
# ============================================================

@dataclass(frozen=True)
class OAuthClient:
    client_id: str
    redirect_uris: frozenset[str]
    allowed_scopes: frozenset[str]
    confidential: bool = False
    client_secret_hash: str | None = None


@dataclass
class AuthorizationCode:
    code_hash: str
    client_id: str
    subject: str
    redirect_uri: str
    scopes: frozenset[str]
    code_challenge: str
    expires_at: int
    consumed: bool = False


@dataclass
class OAuthSession:
    state: str
    client_id: str
    redirect_uri: str
    code_verifier: str
    scopes: frozenset[str]
    expires_at: int


class OAuthAuthorizationServer:

    def __init__(
        self,
        jwt_manager: JWTManager,
        refresh_manager: RefreshTokenManager,
    ):
        self.jwt = jwt_manager
        self.refresh = refresh_manager
        self.clients: dict[str, OAuthClient] = {}
        self.sessions: dict[str, OAuthSession] = {}
        self.codes: dict[str, AuthorizationCode] = {}

    def register_client(self, client: OAuthClient) -> None:

        if not client.client_id or not client.redirect_uris:
            raise ValueError("Client ID and redirect URIs are required")

        if client.confidential and not client.client_secret_hash:
            raise ValueError("Confidential clients require a secret hash")

        self.clients[client.client_id] = client

    def begin_authorization(
        self,
        client_id: str,
        redirect_uri: str,
        scopes: set[str],
        code_verifier: str,
    ) -> tuple[str, str]:

        client = self.clients.get(client_id)

        if not client:
            raise AuthorizationError("Unknown OAuth client")

        if redirect_uri not in client.redirect_uris:
            raise AuthorizationError("Unregistered redirect URI")

        if not scopes.issubset(client.allowed_scopes):
            raise AuthorizationError("Requested scopes are not permitted")

        if not 43 <= len(code_verifier) <= 128:
            raise ValueError("PKCE verifier must contain 43-128 characters")

        if not all(
            char.isalnum() or char in "-._~"
            for char in code_verifier
        ):
            raise ValueError("Invalid PKCE verifier characters")

        challenge = b64url_encode(
            hashlib.sha256(code_verifier.encode()).digest()
        )

        state = secrets.token_urlsafe(32)

        self.sessions[state] = OAuthSession(
            state=state,
            client_id=client_id,
            redirect_uri=redirect_uri,
            code_verifier=code_verifier,
            scopes=frozenset(scopes),
            expires_at=int(time.time()) + 600,
        )

        return state, challenge

    def complete_authorization(
        self,
        state: str,
        authenticated_subject: str,
        user_approved: bool,
    ) -> str:

        session = self.sessions.pop(state, None)

        if not session or session.expires_at <= int(time.time()):
            raise InvalidGrant("Invalid or expired OAuth state")

        if not user_approved:
            raise AuthorizationError("User denied authorization")

        if not authenticated_subject:
            raise AuthorizationError("Authenticated subject required")

        code = secrets.token_urlsafe(32)

        self.codes[hashlib.sha256(code.encode()).hexdigest()] = (
            AuthorizationCode(
                code_hash=hashlib.sha256(code.encode()).hexdigest(),
                client_id=session.client_id,
                subject=authenticated_subject,
                redirect_uri=session.redirect_uri,
                scopes=session.scopes,
                code_challenge=b64url_encode(
                    hashlib.sha256(
                        session.code_verifier.encode()
                    ).digest()
                ),
                expires_at=int(time.time()) + 300,
            )
        )

        return code

    def exchange_code(
        self,
        code: str,
        client_id: str,
        redirect_uri: str,
        code_verifier: str,
        client_secret: str | None = None,
    ) -> dict[str, str]:

        client = self.clients.get(client_id)

        if not client:
            raise InvalidGrant("Unknown OAuth client")

        if client.confidential:
            if not client_secret or not hmac.compare_digest(
                hashlib.sha256(client_secret.encode()).hexdigest(),
                client.client_secret_hash or "",
            ):
                raise InvalidGrant("Invalid client credentials")

        code_hash = hashlib.sha256(code.encode()).hexdigest()
        authorization = self.codes.get(code_hash)

        if not authorization:
            raise InvalidGrant("Unknown authorization code")

        if authorization.consumed:
            raise InvalidGrant("Authorization code already consumed")

        if authorization.expires_at <= int(time.time()):
            raise ExpiredToken("Authorization code expired")

        if authorization.client_id != client_id:
            raise InvalidGrant("Client mismatch")

        if authorization.redirect_uri != redirect_uri:
            raise InvalidGrant("Redirect URI mismatch")

        expected_challenge = b64url_encode(
            hashlib.sha256(code_verifier.encode()).digest()
        )

        if not hmac.compare_digest(
            authorization.code_challenge,
            expected_challenge,
        ):
            raise InvalidGrant("PKCE verification failed")

        # Consume the authorization code before issuing credentials.
        authorization.consumed = True

        access_token = self.jwt.create_access_token(
            subject=authorization.subject,
            audience=client_id,
            scopes=set(authorization.scopes),
        )

        refresh_token = self.refresh.issue(
            authorization.subject,
            set(authorization.scopes),
        )

        return {
            "token_type": "Bearer",
            "access_token": access_token,
            "refresh_token": refresh_token,
            "expires_in": str(ACCESS_TOKEN_TTL),
            "scope": " ".join(sorted(authorization.scopes)),
        }


# ============================================================
# SOCIAL LOGIN IDENTITY FEDERATION
# ============================================================

@dataclass(frozen=True)
class FederatedIdentity:
    provider: ReviewProvider
    provider_subject: str
    email: str
    email_verified: bool


class SocialIdentityRegistry:

    def __init__(self):
        self.identities: dict[tuple[str, str], str] = {}

    def link(
        self,
        identity: FederatedIdentity,
        internal_subject: str,
    ) -> None:

        if not identity.provider_subject or not internal_subject:
            raise ValueError("Identity identifiers are required")

        if not identity.email_verified:
            raise AuthorizationError("Provider email is not verified")

        key = (identity.provider.value, identity.provider_subject)

        existing = self.identities.get(key)

        if existing and existing != internal_subject:
            raise AuthorizationError("Identity already linked to another account")

        self.identities[key] = internal_subject

    def authenticate(self, identity: FederatedIdentity) -> str:

        key = (identity.provider.value, identity.provider_subject)

        subject = self.identities.get(key)

        if not subject:
            raise AuthorizationError("Federated identity is not registered")

        return subject


# ============================================================
# APPLICATION RESOURCE SERVER
# ============================================================

class ResourceServer:

    def __init__(self, jwt_manager: JWTManager, audience: str):
        self.jwt = jwt_manager
        self.audience = audience

    def access_resource(
        self,
        authorization_header: str,
        required_scopes: set[str],
    ) -> dict[str, Any]:

        if not authorization_header.startswith("Bearer "):
            raise InvalidToken("Bearer authorization required")

        token = authorization_header[7:].strip()

        if not token:
            raise InvalidToken("Empty bearer token")

        return self.jwt.verify_access_token(
            token,
            audience=self.audience,
            required_scopes=required_scopes,
        )


# ============================================================
# EXECUTABLE TESTS
# ============================================================

class SecurityTests(unittest.TestCase):

    def setUp(self):
        self.jwt = JWTManager(secrets.token_bytes(32))
        self.refresh = RefreshTokenManager()

    def test_jwt_creation_and_validation(self):
        token = self.jwt.create_access_token(
            "user-101",
            "api.example.com",
            {"profile:read"},
        )

        claims = self.jwt.verify_access_token(
            token,
            "api.example.com",
            {"profile:read"},
        )

        self.assertEqual(claims["sub"], "user-101")

    def test_wrong_audience(self):
        token = self.jwt.create_access_token(
            "user-101",
            "api.example.com",
            {"profile:read"},
        )

        with self.assertRaises(InvalidToken):
            self.jwt.verify_access_token(token, "other-api")

    def test_invalid_signature(self):
        token = self.jwt.create_access_token(
            "user-101",
            "api.example.com",
            {"profile:read"},
        )

        tampered = token[:-1] + ("A" if token[-1] != "A" else "B")

        with self.assertRaises(InvalidToken):
            self.jwt.verify_access_token(tampered, "api.example.com")

    def test_scope_enforcement(self):
        token = self.jwt.create_access_token(
            "user-101",
            "api.example.com",
            {"profile:read"},
        )

        with self.assertRaises(AuthorizationError):
            self.jwt.verify_access_token(
                token,
                "api.example.com",
                {"admin:write"},
            )

    def test_refresh_rotation(self):
        original = self.refresh.issue("user-101", {"profile:read"})

        replacement, subject, scopes = self.refresh.rotate(original)

        self.assertEqual(subject, "user-101")
        self.assertEqual(scopes, {"profile:read"})

        with self.assertRaises(ReplayDetected):
            self.refresh.rotate(original)

        with self.assertRaises(ReplayDetected):
            self.refresh.rotate(replacement)

    def test_oauth_pkce_flow(self):
        server = OAuthAuthorizationServer(self.jwt, self.refresh)

        client = OAuthClient(
            client_id="web-app",
            redirect_uris=frozenset({
                "https://app.example.com/callback"
            }),
            allowed_scopes=frozenset({
                "profile:read",
                "orders:read",
            }),
        )

        server.register_client(client)

        verifier = secrets.token_urlsafe(48)

        state, challenge = server.begin_authorization(
            "web-app",
            "https://app.example.com/callback",
            {"profile:read"},
            verifier,
        )

        self.assertTrue(challenge)

        code = server.complete_authorization(
            state,
            "user-101",
            True,
        )

        tokens = server.exchange_code(
            code,
            "web-app",
            "https://app.example.com/callback",
            verifier,
        )

        self.assertEqual(tokens["token_type"], "Bearer")

        claims = self.jwt.verify_access_token(
            tokens["access_token"],
            "web-app",
        )

        self.assertEqual(claims["sub"], "user-101")

        with self.assertRaises(InvalidGrant):
            server.exchange_code(
                code,
                "web-app",
                "https://app.example.com/callback",
                verifier,
            )

    def test_social_identity_linking(self):
        registry = SocialIdentityRegistry()

        identity = FederatedIdentity(
            ReviewProvider.GOOGLE,
            "google-sub-123",
            "user@example.com",
            True,
        )

        registry.link(identity, "internal-user-101")

        self.assertEqual(
            registry.authenticate(identity),
            "internal-user-101",
        )

    def test_unverified_social_identity(self):
        registry = SocialIdentityRegistry()

        identity = FederatedIdentity(
            ReviewProvider.GOOGLE,
            "google-sub-123",
            "user@example.com",
            False,
        )

        with self.assertRaises(AuthorizationError):
            registry.link(identity, "internal-user-101")


# ============================================================
# DEMONSTRATION
# ============================================================

def main() -> None:

    print("JWT AND OAUTH SECURITY ENGINE")
    print("=" * 45)

    jwt = JWTManager(secrets.token_bytes(32))
    refresh = RefreshTokenManager()

    server = OAuthAuthorizationServer(jwt, refresh)

    client = OAuthClient(
        client_id="enterprise-portal",
        redirect_uris=frozenset({
            "https://portal.example.com/oauth/callback"
        }),
        allowed_scopes=frozenset({
            "profile:read",
            "orders:read",
            "orders:write",
        }),
    )

    server.register_client(client)

    verifier = secrets.token_urlsafe(48)

    state, challenge = server.begin_authorization(
        client_id="enterprise-portal",
        redirect_uri="https://portal.example.com/oauth/callback",
        scopes={"profile:read", "orders:read"},
        code_verifier=verifier,
    )

    print("OAuth state created:", bool(state))
    print("PKCE challenge created:", bool(challenge))

    code = server.complete_authorization(
        state,
        authenticated_subject="employee-2026",
        user_approved=True,
    )

    tokens = server.exchange_code(
        code,
        "enterprise-portal",
        "https://portal.example.com/oauth/callback",
        verifier,
    )

    resource_server = ResourceServer(jwt, "enterprise-portal")

    claims = resource_server.access_resource(
        "Bearer " + tokens["access_token"],
        {"profile:read"},
    )

    print("Authenticated subject:", claims["sub"])
    print("Granted scopes:", claims["scope"])

    new_refresh, subject, scopes = refresh.rotate(
        tokens["refresh_token"]
    )

    print("Refresh rotation successful:", bool(new_refresh))
    print("Refresh owner:", subject)
    print("Rotated scopes:", sorted(scopes))

    print("\nRunning security tests...")
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(
        SecurityTests
    )
    result = unittest.TextTestRunner(verbosity=1).run(suite)

    if not result.wasSuccessful():
        raise SystemExit(1)


if __name__ == "__main__":
    main()
