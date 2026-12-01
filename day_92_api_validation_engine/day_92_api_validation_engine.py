#!/usr/bin/env python3
"""
API Validation Engine
Request validation, schema enforcement, sanitization, and structured errors.

Python 3.10+
Standard library only.
"""

from __future__ import annotations

import json
import logging
import re
import unicodedata
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable
from urllib.parse import urlparse


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("api_validation")


# ============================================================
# 1. DOMAIN TYPES
# ============================================================

class ErrorCode(str, Enum):
    REQUIRED = "REQUIRED"
    INVALID_TYPE = "INVALID_TYPE"
    INVALID_FORMAT = "INVALID_FORMAT"
    OUT_OF_RANGE = "OUT_OF_RANGE"
    UNKNOWN_FIELD = "UNKNOWN_FIELD"
    INVALID_ENUM = "INVALID_ENUM"
    INVALID_SCHEMA = "INVALID_SCHEMA"
    DUPLICATE_VALUE = "DUPLICATE_VALUE"
    INVALID_REQUEST = "INVALID_REQUEST"
    INTERNAL_ERROR = "INTERNAL_ERROR"


class RequestStatus(str, Enum):
    ACCEPTED = "accepted"
    REJECTED = "rejected"


@dataclass(frozen=True)
class ValidationIssue:
    field: str
    code: ErrorCode
    message: str

    def to_dict(self) -> dict[str, str]:
        return {
            "field": self.field,
            "code": self.code.value,
            "message": self.message
        }


@dataclass
class ValidationResult:
    status: RequestStatus
    data: dict[str, Any] = field(default_factory=dict)
    errors: list[ValidationIssue] = field(default_factory=list)

    @property
    def valid(self) -> bool:
        return self.status == RequestStatus.ACCEPTED

    def to_dict(self) -> dict[str, Any]:
        if self.valid:
            return {
                "success": True,
                "data": self.data
            }

        return {
            "success": False,
            "error": {
                "code": "VALIDATION_FAILED",
                "message": "Request validation failed.",
                "details": [issue.to_dict() for issue in self.errors]
            }
        }


# ============================================================
# 2. INPUT SANITIZATION
# ============================================================

class Sanitizer:
    """Applies narrowly defined normalization to input values."""

    CONTROL_CHARACTERS = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]")

    @staticmethod
    def clean_string(value: str) -> str:
        if not isinstance(value, str):
            raise TypeError("Expected a string.")

        value = unicodedata.normalize("NFKC", value)
        value = Sanitizer.CONTROL_CHARACTERS.sub("", value)
        return value.strip()

    @staticmethod
    def clean_email(value: str) -> str:
        value = Sanitizer.clean_string(value)
        return value.casefold()

    @staticmethod
    def clean_username(value: str) -> str:
        value = Sanitizer.clean_string(value).casefold()

        if not re.fullmatch(r"[a-z0-9_]{3,30}", value):
            raise ValueError("Username must contain 3-30 letters, digits or underscores.")

        return value

    @staticmethod
    def clean_url(value: str) -> str:
        value = Sanitizer.clean_string(value)

        parsed = urlparse(value)

        if parsed.scheme != "https":
            raise ValueError("Only HTTPS URLs are accepted.")

        if not parsed.hostname or parsed.username or parsed.password:
            raise ValueError("Invalid URL authority.")

        return value

    @staticmethod
    def reject_markup(value: str) -> str:
        value = Sanitizer.clean_string(value)

        if re.search(r"<[^>]*>", value):
            raise ValueError("HTML markup is not permitted.")

        return value


# ============================================================
# 3. SCHEMA DEFINITIONS
# ============================================================

@dataclass(frozen=True)
class FieldSchema:
    name: str
    expected_type: type
    required: bool = True
    minimum: int | float | None = None
    maximum: int | float | None = None
    min_length: int | None = None
    max_length: int | None = None
    pattern: str | None = None
    allowed_values: tuple[Any, ...] = ()
    sanitizer: Callable[[Any], Any] | None = None
    nullable: bool = False


@dataclass(frozen=True)
class RequestSchema:
    name: str
    fields: tuple[FieldSchema, ...]
    reject_unknown_fields: bool = True

    def __post_init__(self) -> None:
        names = [item.name for item in self.fields]

        if len(names) != len(set(names)):
            raise ValueError("Schema contains duplicate field definitions.")


# ============================================================
# 4. VALIDATION ENGINE
# ============================================================

class APIValidator:

    def validate(
        self,
        payload: Any,
        schema: RequestSchema
    ) -> ValidationResult:

        if not isinstance(payload, dict):
            return ValidationResult(
                RequestStatus.REJECTED,
                errors=[
                    ValidationIssue(
                        "$",
                        ErrorCode.INVALID_TYPE,
                        "Request body must be a JSON object."
                    )
                ]
            )

        validated: dict[str, Any] = {}
        errors: list[ValidationIssue] = []

        field_map = {item.name: item for item in schema.fields}

        # Reject undeclared fields to prevent mass assignment.
        if schema.reject_unknown_fields:
            for key in payload:
                if key not in field_map:
                    errors.append(
                        ValidationIssue(
                            key,
                            ErrorCode.UNKNOWN_FIELD,
                            "Field is not permitted."
                        )
                    )

        for definition in schema.fields:
            name = definition.name

            if name not in payload:
                if definition.required:
                    errors.append(
                        ValidationIssue(
                            name,
                            ErrorCode.REQUIRED,
                            "This field is required."
                        )
                    )
                continue

            value = payload[name]

            if value is None:
                if definition.nullable:
                    validated[name] = None
                else:
                    errors.append(
                        ValidationIssue(
                            name,
                            ErrorCode.INVALID_TYPE,
                            "Null is not permitted."
                        )
                    )
                continue

            # bool is a subclass of int in Python.
            if definition.expected_type is int:
                correct_type = type(value) is int
            elif definition.expected_type in (int, float):
                correct_type = (
                    type(value) in (int, float)
                    and not isinstance(value, bool)
                )
            else:
                correct_type = isinstance(value, definition.expected_type)

            if not correct_type:
                errors.append(
                    ValidationIssue(
                        name,
                        ErrorCode.INVALID_TYPE,
                        f"Expected {definition.expected_type.__name__}."
                    )
                )
                continue

            try:
                if definition.sanitizer:
                    value = definition.sanitizer(value)

                if isinstance(value, str):
                    if (
                        definition.min_length is not None
                        and len(value) < definition.min_length
                    ):
                        raise ValidationFailure(
                            name,
                            ErrorCode.OUT_OF_RANGE,
                            "Value is shorter than permitted."
                        )

                    if (
                        definition.max_length is not None
                        and len(value) > definition.max_length
                    ):
                        raise ValidationFailure(
                            name,
                            ErrorCode.OUT_OF_RANGE,
                            "Value exceeds maximum length."
                        )

                    if (
                        definition.pattern
                        and not re.fullmatch(definition.pattern, value)
                    ):
                        raise ValidationFailure(
                            name,
                            ErrorCode.INVALID_FORMAT,
                            "Value does not match the required format."
                        )

                if isinstance(value, (int, float)) and not isinstance(value, bool):
                    if (
                        definition.minimum is not None
                        and value < definition.minimum
                    ):
                        raise ValidationFailure(
                            name,
                            ErrorCode.OUT_OF_RANGE,
                            "Value is below the minimum."
                        )

                    if (
                        definition.maximum is not None
                        and value > definition.maximum
                    ):
                        raise ValidationFailure(
                            name,
                            ErrorCode.OUT_OF_RANGE,
                            "Value exceeds the maximum."
                        )

                if (
                    definition.allowed_values
                    and value not in definition.allowed_values
                ):
                    raise ValidationFailure(
                        name,
                        ErrorCode.INVALID_ENUM,
                        "Value is not in the permitted set."
                    )

                validated[name] = value

            except ValidationFailure as exc:
                errors.append(exc.issue)

            except (ValueError, TypeError):
                errors.append(
                    ValidationIssue(
                        name,
                        ErrorCode.INVALID_FORMAT,
                        "Value failed sanitization."
                    )
                )

        if errors:
            return ValidationResult(
                RequestStatus.REJECTED,
                errors=errors
            )

        return ValidationResult(
            RequestStatus.ACCEPTED,
            data=validated
        )


class ValidationFailure(Exception):

    def __init__(
        self,
        field_name: str,
        code: ErrorCode,
        message: str
    ):
        super().__init__(message)
        self.issue = ValidationIssue(field_name, code, message)


# ============================================================
# 5. REQUEST MODEL
# ============================================================

EMAIL_PATTERN = r"[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+"

USER_SCHEMA = RequestSchema(
    name="CreateUser",
    fields=(
        FieldSchema(
            name="username",
            expected_type=str,
            min_length=3,
            max_length=30,
            sanitizer=Sanitizer.clean_username
        ),
        FieldSchema(
            name="email",
            expected_type=str,
            max_length=254,
            pattern=EMAIL_PATTERN,
            sanitizer=Sanitizer.clean_email
        ),
        FieldSchema(
            name="age",
            expected_type=int,
            minimum=18,
            maximum=120
        ),
        FieldSchema(
            name="role",
            expected_type=str,
            allowed_values=("user", "editor", "admin"),
            sanitizer=Sanitizer.clean_string
        ),
        FieldSchema(
            name="website",
            expected_type=str,
            required=False,
            max_length=2048,
            sanitizer=Sanitizer.clean_url
        ),
        FieldSchema(
            name="bio",
            expected_type=str,
            required=False,
            max_length=500,
            sanitizer=Sanitizer.reject_markup
        )
    )
)


# ============================================================
# 6. API RESPONSE HANDLING
# ============================================================

class APIResponse:

    @staticmethod
    def create(
        result: ValidationResult
    ) -> tuple[int, dict[str, Any]]:

        if result.valid:
            return 201, result.to_dict()

        return 422, result.to_dict()

    @staticmethod
    def serialize(
        status_code: int,
        body: dict[str, Any]
    ) -> str:

        return json.dumps(
            {
                "status": status_code,
                "body": body
            },
            ensure_ascii=False,
            allow_nan=False
        )


# ============================================================
# 7. REQUEST PIPELINE
# ============================================================

class RequestProcessor:

    def __init__(self):
        self.validator = APIValidator()

    def process(self, raw_body: str) -> tuple[int, dict[str, Any]]:
        try:
            if len(raw_body.encode("utf-8")) > 16_384:
                return 413, {
                    "success": False,
                    "error": {
                        "code": "PAYLOAD_TOO_LARGE",
                        "message": "Request body exceeds 16 KB."
                    }
                }

            payload = json.loads(raw_body)

            result = self.validator.validate(
                payload,
                USER_SCHEMA
            )

            status, response = APIResponse.create(result)

            if not result.valid:
                logger.warning(
                    "Request rejected with %d validation errors.",
                    len(result.errors)
                )

            return status, response

        except json.JSONDecodeError:
            return 400, {
                "success": False,
                "error": {
                    "code": "MALFORMED_JSON",
                    "message": "Request body contains invalid JSON."
                }
            }

        except (UnicodeError, TypeError):
            return 400, {
                "success": False,
                "error": {
                    "code": "INVALID_REQUEST",
                    "message": "Request encoding or structure is invalid."
                }
            }

        except Exception:
            logger.exception("Unexpected request-processing failure.")

            return 500, {
                "success": False,
                "error": {
                    "code": "INTERNAL_ERROR",
                    "message": "An internal error occurred."
                }
            }


# ============================================================
# 8. ADVANCED: CROSS-FIELD VALIDATION
# ============================================================

def validate_password_confirmation(
    payload: dict[str, Any]
) -> list[ValidationIssue]:

    errors = []

    password = payload.get("password")
    confirmation = payload.get("confirm_password")

    if not isinstance(password, str) or not isinstance(confirmation, str):
        return [
            ValidationIssue(
                "password",
                ErrorCode.INVALID_TYPE,
                "Both password fields must be strings."
            )
        ]

    if len(password) < 12:
        errors.append(
            ValidationIssue(
                "password",
                ErrorCode.OUT_OF_RANGE,
                "Password must contain at least 12 characters."
            )
        )

    if password != confirmation:
        errors.append(
            ValidationIssue(
                "confirm_password",
                ErrorCode.INVALID_REQUEST,
                "Password confirmation does not match."
            )
        )

    return errors


# ============================================================
# 9. EXECUTABLE TESTS
# ============================================================

def run_tests() -> None:

    validator = APIValidator()

    valid_request = {
        "username": "Atul_Dev",
        "email": "ATUL@example.com",
        "age": 33,
        "role": "user",
        "website": "https://example.com",
        "bio": "Software developer"
    }

    result = validator.validate(valid_request, USER_SCHEMA)

    assert result.valid
    assert result.data["username"] == "atul_dev"
    assert result.data["email"] == "atul@example.com"

    invalid_request = {
        "username": "ab",
        "email": "invalid-email",
        "age": 15,
        "role": "superuser",
        "password_hash": "unauthorized"
    }

    result = validator.validate(invalid_request, USER_SCHEMA)

    assert not result.valid
    assert len(result.errors) >= 4

    # Boolean values must not pass integer validation.
    boolean_request = {
        "username": "valid_user",
        "email": "valid@example.com",
        "age": True,
        "role": "user"
    }

    assert not validator.validate(boolean_request, USER_SCHEMA).valid

    # Explicit null is different from an absent optional field.
    null_request = {
        "username": "valid_user",
        "email": "valid@example.com",
        "age": 25,
        "role": "user",
        "website": None
    }

    assert not validator.validate(null_request, USER_SCHEMA).valid

    assert validate_password_confirmation({
        "password": "StrongPassword123",
        "confirm_password": "StrongPassword123"
    }) == []

    processor = RequestProcessor()

    status, response = processor.process(
        json.dumps(valid_request)
    )

    assert status == 201
    assert response["success"]

    status, response = processor.process("{invalid json")

    assert status == 400
    assert response["error"]["code"] == "MALFORMED_JSON"

    print("All API validation tests passed.")


# ============================================================
# 10. APPLICATION EXECUTION
# ============================================================

def main() -> None:

    run_tests()

    processor = RequestProcessor()

    sample_requests = [
        {
            "username": "atul_dev",
            "email": "atul@example.com",
            "age": 33,
            "role": "user"
        },
        {
            "username": "ab",
            "email": "wrong",
            "age": 12,
            "role": "root",
            "is_admin": True
        }
    ]

    for request in sample_requests:

        raw = json.dumps(request)

        status, response = processor.process(raw)

        print(f"\nHTTP {status}")
        print(json.dumps(response, indent=2))


if __name__ == "__main__":
    main()
