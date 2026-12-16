"""
Backend System Testing Framework
Demonstrates unit testing, integration testing, API testing,
and database testing using Python's standard library.

Requirements:
    Python 3.10+
    No external dependencies.

Run:
    python backend_testing.py
"""

import json
import sqlite3
import unittest
import urllib.error
import urllib.request
from dataclasses import dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Thread
from typing import Optional


# ============================================================
# APPLICATION LOGIC
# ============================================================

@dataclass
class User:
    user_id: int
    name: str
    email: str


class UserService:
    def __init__(self):
        self.users = {}
        self.next_id = 1

    def create_user(self, name: str, email: str) -> User:
        if not isinstance(name, str) or not name.strip():
            raise ValueError("Name cannot be empty")

        if not isinstance(email, str) or "@" not in email:
            raise ValueError("Invalid email address")

        normalized_email = email.strip().lower()

        if any(
            user.email == normalized_email
            for user in self.users.values()
        ):
            raise ValueError("Email already exists")

        user = User(
            self.next_id,
            name.strip(),
            normalized_email
        )

        self.users[self.next_id] = user
        self.next_id += 1
        return user

    def get_user(self, user_id: int) -> Optional[User]:
        if not isinstance(user_id, int) or isinstance(user_id, bool):
            raise ValueError("User ID must be an integer")

        return self.users.get(user_id)

    def delete_user(self, user_id: int) -> bool:
        if not isinstance(user_id, int) or isinstance(user_id, bool):
            raise ValueError("User ID must be an integer")

        return self.users.pop(user_id, None) is not None


# ============================================================
# DATABASE REPOSITORY
# ============================================================

class UserRepository:
    def __init__(self, connection):
        self.connection = connection

    def initialize(self):
        self.connection.execute("""
            CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE
            )
        """)
        self.connection.commit()

    def create(self, name: str, email: str) -> int:
        cursor = self.connection.execute(
            "INSERT INTO users (name, email) VALUES (?, ?)",
            (name, email)
        )
        self.connection.commit()
        return cursor.lastrowid

    def find_by_id(self, user_id: int):
        return self.connection.execute(
            "SELECT id, name, email FROM users WHERE id = ?",
            (user_id,)
        ).fetchone()

    def count(self) -> int:
        return self.connection.execute(
            "SELECT COUNT(*) FROM users"
        ).fetchone()[0]


# ============================================================
# API SERVER
# ============================================================

api_service = UserService()


class UserAPIHandler(BaseHTTPRequestHandler):

    def send_json(self, status: int, payload: dict):
        body = json.dumps(payload).encode("utf-8")

        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        if self.path != "/users":
            self.send_json(404, {"error": "Route not found"})
            return

        try:
            length = int(self.headers.get("Content-Length", "0"))

            if length <= 0 or length > 65536:
                self.send_json(400, {"error": "Invalid request size"})
                return

            data = json.loads(self.rfile.read(length))

            if not isinstance(data, dict):
                self.send_json(400, {"error": "JSON object required"})
                return

            user = api_service.create_user(
                data.get("name"),
                data.get("email")
            )

            self.send_json(201, {
                "id": user.user_id,
                "name": user.name,
                "email": user.email
            })

        except (ValueError, TypeError) as error:
            self.send_json(400, {"error": str(error)})

        except (json.JSONDecodeError, UnicodeDecodeError):
            self.send_json(400, {"error": "Invalid JSON"})

        except Exception:
            self.send_json(500, {"error": "Internal server error"})

    def do_GET(self):
        if not self.path.startswith("/users/"):
            self.send_json(404, {"error": "Route not found"})
            return

        try:
            user_id = int(self.path.split("/")[-1])

            if user_id <= 0:
                raise ValueError("Invalid user ID")

            user = api_service.get_user(user_id)

            if user is None:
                self.send_json(404, {"error": "User not found"})
                return

            self.send_json(200, {
                "id": user.user_id,
                "name": user.name,
                "email": user.email
            })

        except ValueError as error:
            self.send_json(400, {"error": str(error)})

    def log_message(self, format, *args):
        pass


# ============================================================
# UNIT TESTS
# ============================================================

class UnitTests(unittest.TestCase):

    def setUp(self):
        self.service = UserService()

    def test_create_user(self):
        user = self.service.create_user(
            "Atul",
            "atul@example.com"
        )

        self.assertEqual(user.user_id, 1)
        self.assertEqual(user.name, "Atul")
        self.assertEqual(user.email, "atul@example.com")

    def test_email_normalization(self):
        user = self.service.create_user(
            "Atul",
            "ATUL@EXAMPLE.COM"
        )

        self.assertEqual(user.email, "atul@example.com")

    def test_empty_name_rejected(self):
        with self.assertRaises(ValueError):
            self.service.create_user("", "test@example.com")

    def test_invalid_email_rejected(self):
        with self.assertRaises(ValueError):
            self.service.create_user("Atul", "invalid-email")

    def test_duplicate_email_rejected(self):
        self.service.create_user("Atul", "a@example.com")

        with self.assertRaises(ValueError):
            self.service.create_user("Other", "A@example.com")

    def test_delete_user(self):
        user = self.service.create_user(
            "Atul",
            "atul@example.com"
        )

        self.assertTrue(self.service.delete_user(user.user_id))
        self.assertIsNone(self.service.get_user(user.user_id))


# ============================================================
# DATABASE TESTS
# ============================================================

class DatabaseTests(unittest.TestCase):

    def setUp(self):
        self.connection = sqlite3.connect(":memory:")
        self.repository = UserRepository(self.connection)
        self.repository.initialize()

    def tearDown(self):
        self.connection.close()

    def test_insert_user(self):
        user_id = self.repository.create(
            "Atul",
            "atul@example.com"
        )

        user = self.repository.find_by_id(user_id)

        self.assertIsNotNone(user)
        self.assertEqual(user[1], "Atul")

    def test_parameterized_query(self):
        user_id = self.repository.create(
            "Test",
            "test@example.com"
        )

        self.assertIsNotNone(
            self.repository.find_by_id(user_id)
        )

    def test_duplicate_email_constraint(self):
        self.repository.create("Atul", "a@example.com")

        with self.assertRaises(sqlite3.IntegrityError):
            self.repository.create("Other", "a@example.com")

    def test_record_count(self):
        self.repository.create("A", "a@example.com")
        self.repository.create("B", "b@example.com")

        self.assertEqual(self.repository.count(), 2)


# ============================================================
# INTEGRATION TESTS
# ============================================================

class IntegrationTests(unittest.TestCase):

    def setUp(self):
        self.service = UserService()

    def test_service_create_and_retrieve(self):
        user = self.service.create_user(
            "Integration User",
            "integration@example.com"
        )

        retrieved = self.service.get_user(user.user_id)

        self.assertEqual(retrieved.email, user.email)

    def test_create_delete_workflow(self):
        user = self.service.create_user(
            "Temporary",
            "temporary@example.com"
        )

        self.assertTrue(self.service.delete_user(user.user_id))
        self.assertIsNone(self.service.get_user(user.user_id))


# ============================================================
# API TESTS
# ============================================================

class APITests(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        global api_service

        api_service = UserService()

        cls.server = ThreadingHTTPServer(
            ("127.0.0.1", 0),
            UserAPIHandler
        )

        cls.thread = Thread(
            target=cls.server.serve_forever,
            daemon=True
        )
        cls.thread.start()

        cls.base_url = (
            f"http://127.0.0.1:{cls.server.server_port}"
        )

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join(timeout=5)

    def test_create_user_api(self):
        request = urllib.request.Request(
            self.base_url + "/users",
            data=json.dumps({
                "name": "API User",
                "email": "api@example.com"
            }).encode(),
            headers={"Content-Type": "application/json"},
            method="POST"
        )

        with urllib.request.urlopen(request, timeout=5) as response:
            self.assertEqual(response.status, 201)

            result = json.loads(response.read())

            self.assertEqual(result["email"], "api@example.com")

    def test_get_user_api(self):
        user = api_service.create_user(
            "GET User",
            "get@example.com"
        )

        with urllib.request.urlopen(
            f"{self.base_url}/users/{user.user_id}",
            timeout=5
        ) as response:

            self.assertEqual(response.status, 200)

            result = json.loads(response.read())
            self.assertEqual(result["id"], user.user_id)

    def test_missing_route(self):
        with self.assertRaises(urllib.error.HTTPError) as error:
            urllib.request.urlopen(
                self.base_url + "/missing",
                timeout=5
            )

        self.assertEqual(error.exception.code, 404)


# ============================================================
# TEST RUNNER
# ============================================================

if __name__ == "__main__":
    unittest.main(verbosity=2)
