#!/usr/bin/env python3
"""
REST API Design: Resources, CRUD, HTTP Methods, Status Codes,
Pagination, Filtering, and Sorting.

Runtime: Python 3.10+
Dependencies: Python standard library only.

Run:
    python rest_api.py

Server:
    http://localhost:8000
"""

from __future__ import annotations

import json
import logging
import re
import threading
import uuid

from dataclasses import dataclass, asdict, field
from datetime import datetime, timezone
from enum import Enum
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Optional
from urllib.parse import urlparse, parse_qs


# ---------------------------------------------------------
# Configuration
# ---------------------------------------------------------

HOST = "127.0.0.1"
PORT = 8000
MAX_BODY_SIZE = 1_000_000
MAX_PAGE_SIZE = 100

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s"
)

logger = logging.getLogger("rest-api")


# ---------------------------------------------------------
# HTTP Status Codes
# ---------------------------------------------------------

class StatusCode(Enum):
    OK = 200
    CREATED = 201
    NO_CONTENT = 204
    BAD_REQUEST = 400
    UNAUTHORIZED = 401
    FORBIDDEN = 403
    NOT_FOUND = 404
    METHOD_NOT_ALLOWED = 405
    CONFLICT = 409
    UNPROCESSABLE_ENTITY = 422
    TOO_MANY_REQUESTS = 429
    INTERNAL_SERVER_ERROR = 500


class APIError(Exception):
    def __init__(
        self,
        status: StatusCode,
        message: str,
        details: Optional[dict] = None
    ):
        super().__init__(message)
        self.status = status
        self.details = details or {}


# ---------------------------------------------------------
# Domain Model
# ---------------------------------------------------------

@dataclass
class Product:
    id: str
    name: str
    category: str
    price: float
    stock: int
    created_at: str
    updated_at: str
    version: int = 1


@dataclass
class APIResponse:
    status: StatusCode
    data: Any = None
    message: str = ""


# ---------------------------------------------------------
# Validation
# ---------------------------------------------------------

class ProductValidator:

    ALLOWED_FIELDS = {
        "name",
        "category",
        "price",
        "stock"
    }

    @staticmethod
    def validate(payload: Any, partial: bool = False) -> dict:

        if not isinstance(payload, dict):
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Request body must be a JSON object"
            )

        unknown = set(payload) - ProductValidator.ALLOWED_FIELDS

        if unknown:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Unknown fields supplied",
                {"fields": sorted(unknown)}
            )

        required = {"name", "category", "price", "stock"}

        if not partial:
            missing = required - set(payload)

            if missing:
                raise APIError(
                    StatusCode.BAD_REQUEST,
                    "Required fields are missing",
                    {"fields": sorted(missing)}
                )

        result = {}

        for field_name, value in payload.items():

            if field_name in {"name", "category"}:

                if not isinstance(value, str):
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        f"{field_name} must be a string"
                    )

                value = value.strip()

                if not value or len(value) > 120:
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        f"{field_name} must contain 1 to 120 characters"
                    )

            elif field_name == "price":

                if isinstance(value, bool) or not isinstance(
                    value, (int, float)
                ):
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        "Price must be numeric"
                    )

                if not 0 <= value <= 1_000_000_000:
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        "Price is outside the permitted range"
                    )

                value = round(float(value), 2)

            elif field_name == "stock":

                if isinstance(value, bool) or not isinstance(value, int):
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        "Stock must be an integer"
                    )

                if not 0 <= value <= 1_000_000:
                    raise APIError(
                        StatusCode.UNPROCESSABLE_ENTITY,
                        "Stock must be between 0 and 1000000"
                    )

            result[field_name] = value

        return result


# ---------------------------------------------------------
# Resource Repository
# ---------------------------------------------------------

class ProductRepository:

    def __init__(self):
        self._products: dict[str, Product] = {}
        self._lock = threading.RLock()

    @staticmethod
    def timestamp() -> str:
        return datetime.now(timezone.utc).isoformat()

    def create(self, payload: dict) -> Product:

        with self._lock:

            now = self.timestamp()

            product = Product(
                id=str(uuid.uuid4()),
                name=payload["name"],
                category=payload["category"],
                price=payload["price"],
                stock=payload["stock"],
                created_at=now,
                updated_at=now
            )

            self._products[product.id] = product

            return product

    def get(self, product_id: str) -> Product:

        with self._lock:

            product = self._products.get(product_id)

            if product is None:
                raise APIError(
                    StatusCode.NOT_FOUND,
                    "Product not found"
                )

            return product

    def update(
        self,
        product_id: str,
        payload: dict,
        replace: bool = False,
        expected_version: Optional[int] = None
    ) -> Product:

        with self._lock:

            product = self.get(product_id)

            if (
                expected_version is not None
                and product.version != expected_version
            ):
                raise APIError(
                    StatusCode.CONFLICT,
                    "Resource version conflict",
                    {"current_version": product.version}
                )

            if replace:
                required = {"name", "category", "price", "stock"}

                if set(payload) != required:
                    raise APIError(
                        StatusCode.BAD_REQUEST,
                        "PUT requires all resource fields"
                    )

            for key, value in payload.items():
                setattr(product, key, value)

            product.updated_at = self.timestamp()
            product.version += 1

            return product

    def delete(self, product_id: str) -> None:

        with self._lock:

            if product_id not in self._products:
                raise APIError(
                    StatusCode.NOT_FOUND,
                    "Product not found"
                )

            del self._products[product_id]

    def list_products(
        self,
        page: int = 1,
        page_size: int = 10,
        category: Optional[str] = None,
        min_price: Optional[float] = None,
        max_price: Optional[float] = None,
        search: Optional[str] = None,
        sort_by: str = "created_at",
        order: str = "desc"
    ) -> dict:

        if page < 1:
            raise APIError(StatusCode.BAD_REQUEST, "Page must be positive")

        if not 1 <= page_size <= MAX_PAGE_SIZE:
            raise APIError(
                StatusCode.BAD_REQUEST,
                f"Page size must be between 1 and {MAX_PAGE_SIZE}"
            )

        if min_price is not None and max_price is not None:
            if min_price > max_price:
                raise APIError(
                    StatusCode.BAD_REQUEST,
                    "min_price cannot exceed max_price"
                )

        allowed_sort_fields = {
            "name", "category", "price", "stock", "created_at"
        }

        if sort_by not in allowed_sort_fields:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Unsupported sorting field"
            )

        if order not in {"asc", "desc"}:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Sort order must be asc or desc"
            )

        with self._lock:

            products = list(self._products.values())

        if category:
            products = [
                p for p in products
                if p.category.casefold() == category.casefold()
            ]

        if min_price is not None:
            products = [p for p in products if p.price >= min_price]

        if max_price is not None:
            products = [p for p in products if p.price <= max_price]

        if search:
            term = search.casefold()

            products = [
                p for p in products
                if term in p.name.casefold()
                or term in p.category.casefold()
            ]

        products.sort(
            key=lambda p: (getattr(p, sort_by), p.id),
            reverse=(order == "desc")
        )

        total = len(products)
        start = (page - 1) * page_size
        records = products[start:start + page_size]

        return {
            "items": [asdict(p) for p in records],
            "pagination": {
                "page": page,
                "page_size": page_size,
                "total_items": total,
                "total_pages": (total + page_size - 1) // page_size
            }
        }


# ---------------------------------------------------------
# REST Service
# ---------------------------------------------------------

class ProductService:

    def __init__(self):
        self.repository = ProductRepository()

    def create(self, payload: Any) -> APIResponse:

        validated = ProductValidator.validate(payload)

        product = self.repository.create(validated)

        return APIResponse(
            StatusCode.CREATED,
            asdict(product),
            "Product created"
        )

    def retrieve(self, product_id: str) -> APIResponse:

        product = self.repository.get(product_id)

        return APIResponse(
            StatusCode.OK,
            asdict(product),
            "Product retrieved"
        )

    def replace(self, product_id: str, payload: Any) -> APIResponse:

        validated = ProductValidator.validate(payload)

        product = self.repository.update(
            product_id,
            validated,
            replace=True
        )

        return APIResponse(
            StatusCode.OK,
            asdict(product),
            "Product replaced"
        )

    def patch(self, product_id: str, payload: Any) -> APIResponse:

        validated = ProductValidator.validate(payload, partial=True)

        if not validated:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "PATCH requires at least one field"
            )

        product = self.repository.update(
            product_id,
            validated
        )

        return APIResponse(
            StatusCode.OK,
            asdict(product),
            "Product updated"
        )

    def remove(self, product_id: str) -> APIResponse:

        self.repository.delete(product_id)

        return APIResponse(
            StatusCode.NO_CONTENT,
            None,
            "Product deleted"
        )

    def list(self, parameters: dict) -> APIResponse:

        def get_integer(name, default):
            try:
                return int(parameters.get(name, [default])[0])
            except (ValueError, TypeError):
                raise APIError(
                    StatusCode.BAD_REQUEST,
                    f"{name} must be an integer"
                )

        def get_number(name):
            value = parameters.get(name, [None])[0]

            if value is None:
                return None

            try:
                number = float(value)

                if number != number or number in (float("inf"), float("-inf")):
                    raise ValueError

                return number

            except ValueError:
                raise APIError(
                    StatusCode.BAD_REQUEST,
                    f"{name} must be a finite number"
                )

        result = self.repository.list_products(
            page=get_integer("page", 1),
            page_size=get_integer("page_size", 10),
            category=parameters.get("category", [None])[0],
            min_price=get_number("min_price"),
            max_price=get_number("max_price"),
            search=parameters.get("search", [None])[0],
            sort_by=parameters.get("sort_by", ["created_at"])[0],
            order=parameters.get("order", ["desc"])[0]
        )

        return APIResponse(StatusCode.OK, result, "Products retrieved")


# ---------------------------------------------------------
# HTTP Controller
# ---------------------------------------------------------

service = ProductService()


class RESTHandler(BaseHTTPRequestHandler):

    server_version = "ProductAPI/1.0"

    def send_json(self, status: StatusCode, data: Any):

        self.send_response(status.value)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")

        if status == StatusCode.CREATED and isinstance(data, dict):
            self.send_header(
                "Location",
                f"/api/v1/products/{data['id']}"
            )

        self.end_headers()

        if status != StatusCode.NO_CONTENT:
            self.wfile.write(
                json.dumps(data, default=str).encode("utf-8")
            )

    def read_json(self):

        content_length = self.headers.get("Content-Length")

        if content_length is None:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Content-Length is required"
            )

        try:
            length = int(content_length)
        except ValueError:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Invalid Content-Length"
            )

        if length < 0 or length > MAX_BODY_SIZE:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Request body size is invalid"
            )

        if self.headers.get("Transfer-Encoding"):
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Transfer-Encoding is not supported"
            )

        try:
            raw = self.rfile.read(length)
            return json.loads(raw.decode("utf-8"))

        except (UnicodeDecodeError, json.JSONDecodeError):
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Malformed JSON request"
            )

    def handle_error(self, error: APIError):

        self.send_json(
            error.status,
            {
                "error": {
                    "message": str(error),
                    "details": error.details
                }
            }
        )

    def handle_exception(self, error: Exception):

        logger.exception("Unexpected API error")

        self.send_json(
            StatusCode.INTERNAL_SERVER_ERROR,
            {"error": {"message": "Internal server error"}}
        )

    def dispatch(self):

        try:

            parsed = urlparse(self.path)
            path = parsed.path
            parameters = parse_qs(parsed.query)

            if path == "/health":
                self.send_json(
                    StatusCode.OK,
                    {"status": "healthy"}
                )
                return

            base = "/api/v1/products"

            if path == base:

                if self.command == "GET":
                    response = service.list(parameters)

                elif self.command == "POST":
                    response = service.create(self.read_json())

                else:
                    self.send_json(
                        StatusCode.METHOD_NOT_ALLOWED,
                        {"error": {"message": "Method not allowed"}}
                    )
                    return

            else:

                match = re.fullmatch(
                    r"/api/v1/products/([0-9a-fA-F-]{36})",
                    path
                )

                if not match:
                    raise APIError(
                        StatusCode.NOT_FOUND,
                        "Endpoint not found"
                    )

                product_id = match.group(1)

                if self.command == "GET":
                    response = service.retrieve(product_id)

                elif self.command == "PUT":
                    response = service.replace(
                        product_id,
                        self.read_json()
                    )

                elif self.command == "PATCH":
                    response = service.patch(
                        product_id,
                        self.read_json()
                    )

                elif self.command == "DELETE":
                    response = service.remove(product_id)

                else:
                    self.send_json(
                        StatusCode.METHOD_NOT_ALLOWED,
                        {"error": {"message": "Method not allowed"}}
                    )
                    return

            if response.status == StatusCode.NO_CONTENT:
                self.send_response(response.status.value)
                self.end_headers()
            else:
                self.send_json(
                    response.status,
                    response.data
                )

        except APIError as error:
            self.handle_error(error)

        except (BrokenPipeError, ConnectionResetError):
            logger.warning("Client disconnected")

        except Exception as error:
            self.handle_exception(error)

    def do_GET(self):
        self.dispatch()

    def do_POST(self):
        self.dispatch()

    def do_PUT(self):
        self.dispatch()

    def do_PATCH(self):
        self.dispatch()

    def do_DELETE(self):
        self.dispatch()

    def log_message(self, format_string, *args):
        logger.info("%s - %s", self.address_string(), format_string % args)


# ---------------------------------------------------------
# Demonstration and Tests
# ---------------------------------------------------------

def run_tests():

    repository = ProductRepository()

    product = repository.create({
        "name": "Enterprise Server",
        "category": "Hardware",
        "price": 125000.00,
        "stock": 8
    })

    assert product.version == 1
    assert repository.get(product.id).name == "Enterprise Server"

    updated = repository.update(
        product.id,
        {"stock": 12}
    )

    assert updated.stock == 12
    assert updated.version == 2

    results = repository.list_products(
        category="hardware",
        page=1,
        page_size=10
    )

    assert results["pagination"]["total_items"] == 1

    repository.delete(product.id)

    try:
        repository.get(product.id)
        raise AssertionError("Deleted resource should not exist")
    except APIError as error:
        assert error.status == StatusCode.NOT_FOUND

    try:
        ProductValidator.validate({
            "name": "Invalid",
            "category": "Test",
            "price": -1,
            "stock": 1
        })
        raise AssertionError("Negative price should fail")
    except APIError:
        pass

    print("All repository tests passed.")


def seed_data():

    examples = [
        {
            "name": "Enterprise Server",
            "category": "Hardware",
            "price": 125000,
            "stock": 8
        },
        {
            "name": "Security Appliance",
            "category": "Security",
            "price": 85000,
            "stock": 15
        },
        {
            "name": "Cloud Monitoring License",
            "category": "Software",
            "price": 15000,
            "stock": 50
        }
    ]

    for item in examples:
        service.create(item)


def main():

    run_tests()
    seed_data()

    server = ThreadingHTTPServer(
        (HOST, PORT),
        RESTHandler
    )

    server.daemon_threads = True

    logger.info("REST API listening at http://%s:%s", HOST, PORT)

    try:
        server.serve_forever()

    except KeyboardInterrupt:
        logger.info("Shutting down REST API")

    finally:
        server.server_close()


if __name__ == "__main__":
    main()
