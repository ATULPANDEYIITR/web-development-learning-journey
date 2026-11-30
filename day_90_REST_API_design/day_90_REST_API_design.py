#!/usr/bin/env python3
"""
REST API Design: Resources, CRUD, HTTP Methods, Status Codes,
Pagination, Filtering, and Sorting.

A self-contained REST API implementation using Python's standard library.
Run: python rest_api.py
"""

from __future__ import annotations

import json
import re
import threading
import unittest

from dataclasses import dataclass, asdict
from datetime import datetime, timezone
from enum import Enum
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs
from typing import Any


# ---------------------------------------------------------
# HTTP STATUS CODES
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
    INTERNAL_SERVER_ERROR = 500


# ---------------------------------------------------------
# DOMAIN MODEL
# ---------------------------------------------------------

@dataclass
class Product:
    id: int
    name: str
    category: str
    price: float
    stock: int
    created_at: str

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


class APIError(Exception):

    def __init__(
        self,
        status: StatusCode,
        message: str,
        details: Any = None
    ):
        self.status = status
        self.message = message
        self.details = details
        super().__init__(message)


# ---------------------------------------------------------
# REQUEST VALIDATION
# ---------------------------------------------------------

def validate_product(data: Any, partial: bool = False) -> dict:

    if not isinstance(data, dict):
        raise APIError(
            StatusCode.BAD_REQUEST,
            "Request body must be a JSON object."
        )

    allowed = {"name", "category", "price", "stock"}

    unknown = set(data) - allowed

    if unknown:
        raise APIError(
            StatusCode.BAD_REQUEST,
            "Unknown fields.",
            sorted(unknown)
        )

    required = {"name", "category", "price", "stock"}

    if not partial:
        missing = required - set(data)

        if missing:
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Required fields are missing.",
                sorted(missing)
            )

    if partial and not data:
        raise APIError(
            StatusCode.BAD_REQUEST,
            "At least one field is required."
        )

    result = {}

    if "name" in data:
        value = data["name"]

        if not isinstance(value, str) or not value.strip():
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Name must be a non-empty string."
            )

        if len(value.strip()) > 120:
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Name exceeds 120 characters."
            )

        result["name"] = value.strip()

    if "category" in data:
        value = data["category"]

        if not isinstance(value, str) or not value.strip():
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Category must be a non-empty string."
            )

        result["category"] = value.strip()

    if "price" in data:
        value = data["price"]

        if isinstance(value, bool) or not isinstance(
            value, (int, float)
        ):
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Price must be numeric."
            )

        if value < 0 or value > 10000000:
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Price is outside the permitted range."
            )

        result["price"] = round(float(value), 2)

    if "stock" in data:
        value = data["stock"]

        if type(value) is not int or value < 0:
            raise APIError(
                StatusCode.UNPROCESSABLE_ENTITY,
                "Stock must be a non-negative integer."
            )

        result["stock"] = value

    return result


# ---------------------------------------------------------
# RESOURCE REPOSITORY
# ---------------------------------------------------------

class ProductRepository:

    def __init__(self):
        self._products: dict[int, Product] = {}
        self._next_id = 1
        self._lock = threading.RLock()

    def create(self, data: dict) -> Product:

        with self._lock:
            product = Product(
                id=self._next_id,
                created_at=datetime.now(
                    timezone.utc
                ).isoformat(),
                **data
            )

            self._products[product.id] = product
            self._next_id += 1

            return product

    def get(self, product_id: int) -> Product:

        with self._lock:
            product = self._products.get(product_id)

            if product is None:
                raise APIError(
                    StatusCode.NOT_FOUND,
                    "Product not found."
                )

            return product

    def update(
        self,
        product_id: int,
        data: dict,
        replace: bool = False
    ) -> Product:

        with self._lock:

            current = self.get(product_id)

            if replace:
                new_data = validate_product(data)
            else:
                new_data = current.to_dict()
                new_data.update(data)

                new_data = {
                    key: new_data[key]
                    for key in ("name", "category", "price", "stock")
                }

                new_data = validate_product(new_data)

            updated = Product(
                id=product_id,
                created_at=current.created_at,
                **new_data
            )

            self._products[product_id] = updated

            return updated

    def delete(self, product_id: int) -> None:

        with self._lock:

            if product_id not in self._products:
                raise APIError(
                    StatusCode.NOT_FOUND,
                    "Product not found."
                )

            del self._products[product_id]

    def list_products(
        self,
        page: int = 1,
        limit: int = 10,
        category: str | None = None,
        min_price: float | None = None,
        max_price: float | None = None,
        sort_by: str = "id",
        order: str = "asc"
    ) -> dict:

        if page < 1:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Page must be positive."
            )

        if limit < 1 or limit > 100:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Limit must be between 1 and 100."
            )

        allowed_sort = {
            "id", "name", "category", "price", "stock"
        }

        if sort_by not in allowed_sort:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Unsupported sorting field."
            )

        if order not in {"asc", "desc"}:
            raise APIError(
                StatusCode.BAD_REQUEST,
                "Order must be asc or desc."
            )

        if min_price is not None and max_price is not None:
            if min_price > max_price:
                raise APIError(
                    StatusCode.BAD_REQUEST,
                    "Minimum price exceeds maximum price."
                )

        with self._lock:
            records = list(self._products.values())

        if category:
            records = [
                p for p in records
                if p.category.casefold() == category.casefold()
            ]

        if min_price is not None:
            records = [
                p for p in records if p.price >= min_price
            ]

        if max_price is not None:
            records = [
                p for p in records if p.price <= max_price
            ]

        # A stable secondary key makes pagination deterministic.
        records.sort(
            key=lambda p: (
                getattr(p, sort_by),
                p.id
            ),
            reverse=(order == "desc")
        )

        total = len(records)
        offset = (page - 1) * limit

        selected = records[offset:offset + limit]

        return {
            "data": [p.to_dict() for p in selected],
            "pagination": {
                "page": page,
                "limit": limit,
                "total": total,
                "total_pages": (
                    (total + limit - 1) // limit
                ),
                "has_next": offset + limit < total,
                "has_previous": page > 1
            }
        }


# ---------------------------------------------------------
# API SERVICE
# ---------------------------------------------------------

class ProductAPI:

    def __init__(self):
        self.repository = ProductRepository()

    def handle(
        self,
        method: str,
        path: str,
        query: dict[str, list[str]],
        body: Any = None
    ) -> tuple[int, dict | None]:

        method = method.upper()

        if path == "/api/v1/products":

            if method == "POST":
                product = self.repository.create(
                    validate_product(body)
                )

                return (
                    StatusCode.CREATED.value,
                    product.to_dict()
                )

            if method == "GET":

                def get_parameter(name, converter, default=None):
                    values = query.get(name)

                    if not values:
                        return default

                    try:
                        return converter(values[0])
                    except (ValueError, TypeError):
                        raise APIError(
                            StatusCode.BAD_REQUEST,
                            f"Invalid parameter: {name}"
                        )

                result = self.repository.list_products(
                    page=get_parameter("page", int, 1),
                    limit=get_parameter("limit", int, 10),
                    category=get_parameter("category"),
                    min_price=get_parameter("min_price", float),
                    max_price=get_parameter("max_price", float),
                    sort_by=get_parameter("sort_by", str, "id"),
                    order=get_parameter("order", str, "asc")
                )

                return StatusCode.OK.value, result

            raise APIError(
                StatusCode.METHOD_NOT_ALLOWED,
                "Method not allowed for products collection."
            )

        match = re.fullmatch(
            r"/api/v1/products/([1-9][0-9]*)",
            path
        )

        if match:

            product_id = int(match.group(1))

            if method == "GET":
                return (
                    StatusCode.OK.value,
                    self.repository.get(product_id).to_dict()
                )

            if method == "PUT":
                product = self.repository.update(
                    product_id,
                    body,
                    replace=True
                )

                return StatusCode.OK.value, product.to_dict()

            if method == "PATCH":
                data = validate_product(body, partial=True)

                product = self.repository.update(
                    product_id,
                    data
                )

                return StatusCode.OK.value, product.to_dict()

            if method == "DELETE":
                self.repository.delete(product_id)

                return StatusCode.NO_CONTENT.value, None

            raise APIError(
                StatusCode.METHOD_NOT_ALLOWED,
                "Method not allowed for this resource."
            )

        raise APIError(
            StatusCode.NOT_FOUND,
            "API endpoint not found."
        )


# ---------------------------------------------------------
# HTTP SERVER
# ---------------------------------------------------------

api = ProductAPI()


class RESTRequestHandler(BaseHTTPRequestHandler):

    server_version = "LearningRESTAPI/1.0"

    def send_json(self, status: int, payload: dict | None):

        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")

        if payload is None:
            self.send_header("Content-Length", "0")
            self.end_headers()
            return

        encoded = json.dumps(
            payload,
            ensure_ascii=False
        ).encode("utf-8")

        self.send_header(
            "Content-Length",
            str(len(encoded))
        )

        self.end_headers()
        self.wfile.write(encoded)

    def handle_request(self):

        try:
            parsed = urlparse(self.path)

            if not parsed.path.startswith("/api/v1/"):
                raise APIError(
                    StatusCode.NOT_FOUND,
                    "Unknown API version or endpoint."
                )

            body = None

            if self.command in {"POST", "PUT", "PATCH"}:

                content_type = self.headers.get(
                    "Content-Type", ""
                )

                if content_type.split(";")[0].strip().lower() != (
                    "application/json"
                ):
                    raise APIError(
                        StatusCode.BAD_REQUEST,
                        "Content-Type must be application/json."
                    )

                length = int(
                    self.headers.get("Content-Length", "0")
                )

                if length <= 0 or length > 1024 * 1024:
                    raise APIError(
                        StatusCode.BAD_REQUEST,
                        "Request body size is invalid."
                    )

                raw = self.rfile.read(length)

                try:
                    body = json.loads(raw)
                except (json.JSONDecodeError, UnicodeDecodeError):
                    raise APIError(
                        StatusCode.BAD_REQUEST,
                        "Malformed JSON request body."
                    )

            status, result = api.handle(
                self.command,
                parsed.path,
                parse_qs(parsed.query),
                body
            )

            self.send_json(status, result)

        except APIError as error:

            payload = {
                "error": {
                    "status": error.status.value,
                    "message": error.message
                }
            }

            if error.details is not None:
                payload["error"]["details"] = error.details

            self.send_json(error.status.value, payload)

        except (BrokenPipeError, ConnectionResetError):
            pass

        except Exception:
            self.log_exception()
            self.send_json(
                StatusCode.INTERNAL_SERVER_ERROR.value,
                {
                    "error": {
                        "status": 500,
                        "message": "Internal server error."
                    }
                }
            )

    def log_exception(self):
        import traceback
        traceback.print_exc()

    do_GET = handle_request
    do_POST = handle_request
    do_PUT = handle_request
    do_PATCH = handle_request
    do_DELETE = handle_request

    def log_message(self, format_string, *args):
        print(
            f"[HTTP] {self.client_address[0]} "
            f"{format_string % args}"
        )


# ---------------------------------------------------------
# AUTOMATED TESTS
# ---------------------------------------------------------

class RESTAPITests(unittest.TestCase):

    def setUp(self):
        self.api = ProductAPI()

    def create_product(self, name, category, price, stock):
        return self.api.handle(
            "POST",
            "/api/v1/products",
            {},
            {
                "name": name,
                "category": category,
                "price": price,
                "stock": stock
            }
        )

    def test_create_and_retrieve(self):

        status, product = self.create_product(
            "Laptop", "Electronics", 75000, 5
        )

        self.assertEqual(status, 201)

        status, result = self.api.handle(
            "GET",
            f"/api/v1/products/{product['id']}",
            {}
        )

        self.assertEqual(status, 200)
        self.assertEqual(result["name"], "Laptop")

    def test_patch(self):

        _, product = self.create_product(
            "Mouse", "Electronics", 500, 20
        )

        status, result = self.api.handle(
            "PATCH",
            f"/api/v1/products/{product['id']}",
            {},
            {"price": 450}
        )

        self.assertEqual(status, 200)
        self.assertEqual(result["price"], 450)

    def test_delete(self):

        _, product = self.create_product(
            "Keyboard", "Electronics", 1200, 10
        )

        status, result = self.api.handle(
            "DELETE",
            f"/api/v1/products/{product['id']}",
            {}
        )

        self.assertEqual(status, 204)
        self.assertIsNone(result)

    def test_invalid_price(self):

        with self.assertRaises(APIError):
            self.create_product(
                "Invalid", "Test", -10, 1
            )

    def test_pagination(self):

        for i in range(5):
            self.create_product(
                f"Product {i}",
                "General",
                100 + i,
                10
            )

        _, result = self.api.handle(
            "GET",
            "/api/v1/products",
            {"page": ["1"], "limit": ["2"]}
        )

        self.assertEqual(len(result["data"]), 2)
        self.assertEqual(result["pagination"]["total"], 5)

    def test_invalid_sort(self):

        with self.assertRaises(APIError):
            self.api.handle(
                "GET",
                "/api/v1/products",
                {"sort_by": ["unknown"]}
            )


def seed_data():

    products = [
        ("Laptop Pro", "Electronics", 85000, 12),
        ("Mechanical Keyboard", "Electronics", 4500, 30),
        ("Office Chair", "Furniture", 12000, 8),
        ("Monitor 27", "Electronics", 22000, 15),
        ("Desk", "Furniture", 9500, 6),
        ("Wireless Mouse", "Electronics", 900, 40)
    ]

    for name, category, price, stock in products:
        api.repository.create(
            validate_product({
                "name": name,
                "category": category,
                "price": price,
                "stock": stock
            })
        )


def main():

    import argparse

    parser = argparse.ArgumentParser(
        description="REST API Design demonstration"
    )

    parser.add_argument(
        "--test",
        action="store_true",
        help="Run automated tests"
    )

    parser.add_argument(
        "--port",
        type=int,
        default=8000
    )

    args = parser.parse_args()

    if args.test:
        unittest.main(argv=["rest_api.py"], exit=False)
        return

    if not 1024 <= args.port <= 65535:
        raise SystemExit("Port must be between 1024 and 65535.")

    seed_data()

    server = ThreadingHTTPServer(
        ("127.0.0.1", args.port),
        RESTRequestHandler
    )

    print(f"REST API running at http://127.0.0.1:{args.port}")
    print("Endpoint: /api/v1/products")
    print("Press Ctrl+C to stop.")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nShutting down.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
