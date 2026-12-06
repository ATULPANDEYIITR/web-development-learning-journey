#!/usr/bin/env python3
"""
Relational ORM Learning System
Demonstrates:
- Entity models and object-relational mapping
- Primary and foreign keys
- One-to-many and many-to-many relationships
- Identity map and object hydration
- CRUD operations and parameterized queries
- Schema migrations and version tracking
- Transactions and rollback
- Lazy relationship loading
- Validation and integrity enforcement

Runtime: Python 3.10+
Dependencies: Python standard library only
"""

from __future__ import annotations

import sqlite3
import tempfile
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Optional


# ============================================================
# 1. DOMAIN MODELS
# ============================================================

@dataclass
class User:
    id: Optional[int]
    name: str
    email: str


@dataclass
class Post:
    id: Optional[int]
    user_id: int
    title: str
    content: str
    comments: list["Comment"] = field(default_factory=list)


@dataclass
class Comment:
    id: Optional[int]
    post_id: int
    body: str


@dataclass
class Tag:
    id: Optional[int]
    name: str


# ============================================================
# 2. CUSTOM EXCEPTIONS
# ============================================================

class ORMError(Exception):
    pass


class ValidationError(ORMError):
    pass


class EntityNotFoundError(ORMError):
    pass


class MigrationError(ORMError):
    pass


# ============================================================
# 3. ENTITY VALIDATION
# ============================================================

def validate_user(user: User) -> None:
    if not user.name or len(user.name.strip()) < 2:
        raise ValidationError("User name must contain at least two characters.")

    if not user.email or "@" not in user.email:
        raise ValidationError("A valid email address is required.")


def validate_post(post: Post) -> None:
    if post.user_id <= 0:
        raise ValidationError("A valid author ID is required.")

    if not post.title.strip():
        raise ValidationError("Post title cannot be empty.")

    if len(post.title) > 200:
        raise ValidationError("Post title exceeds 200 characters.")


# ============================================================
# 4. DATABASE CONNECTION AND MIGRATIONS
# ============================================================

class Database:
    def __init__(self, path: str):
        self.path = path
        self.connection = sqlite3.connect(path)
        self.connection.row_factory = sqlite3.Row
        self.connection.execute("PRAGMA foreign_keys = ON")
        self.connection.execute("PRAGMA busy_timeout = 5000")
        self.connection.execute("""
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                description TEXT NOT NULL,
                applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            )
        """)
        self.connection.commit()

    def migrate(self) -> None:
        migrations = [
            (
                1,
                "Create users and posts",
                [
                    """
                    CREATE TABLE users (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT NOT NULL,
                        email TEXT NOT NULL UNIQUE,
                        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
                    )
                    """,
                    """
                    CREATE TABLE posts (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        user_id INTEGER NOT NULL,
                        title TEXT NOT NULL CHECK(length(title) <= 200),
                        content TEXT NOT NULL,
                        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                        FOREIGN KEY(user_id) REFERENCES users(id)
                            ON DELETE CASCADE
                    )
                    """,
                    "CREATE INDEX idx_posts_user_id ON posts(user_id)",
                ],
            ),
            (
                2,
                "Create comments and tags",
                [
                    """
                    CREATE TABLE comments (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        post_id INTEGER NOT NULL,
                        body TEXT NOT NULL,
                        FOREIGN KEY(post_id) REFERENCES posts(id)
                            ON DELETE CASCADE
                    )
                    """,
                    """
                    CREATE TABLE tags (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT NOT NULL UNIQUE
                    )
                    """,
                    """
                    CREATE TABLE post_tags (
                        post_id INTEGER NOT NULL,
                        tag_id INTEGER NOT NULL,
                        PRIMARY KEY(post_id, tag_id),
                        FOREIGN KEY(post_id) REFERENCES posts(id)
                            ON DELETE CASCADE,
                        FOREIGN KEY(tag_id) REFERENCES tags(id)
                            ON DELETE CASCADE
                    )
                    """,
                    "CREATE INDEX idx_comments_post ON comments(post_id)",
                ],
            ),
        ]

        for version, description, statements in migrations:
            current = self.connection.execute(
                "SELECT 1 FROM schema_migrations WHERE version = ?",
                (version,),
            ).fetchone()

            if current:
                continue

            try:
                with self.connection:
                    for statement in statements:
                        self.connection.execute(statement)

                    self.connection.execute(
                        """
                        INSERT INTO schema_migrations(version, description)
                        VALUES (?, ?)
                        """,
                        (version, description),
                    )
            except sqlite3.Error as exc:
                raise MigrationError(
                    f"Migration {version} failed: {exc}"
                ) from exc

    def close(self) -> None:
        self.connection.close()


# ============================================================
# 5. LIGHTWEIGHT OBJECT-RELATIONAL MAPPER
# ============================================================

class Session:
    """
    A session provides:
    - Database access
    - Entity hydration
    - Identity-map behavior
    - Relationship loading
    - Transaction boundaries

    The identity map ensures one Python object per entity type
    and database primary key within this session.
    """

    def __init__(self, database: Database):
        self.db = database
        self.identity_map: dict[tuple[type, int], Any] = {}

    def _remember(self, entity: Any) -> Any:
        if entity.id is not None:
            key = (type(entity), entity.id)

            existing = self.identity_map.get(key)

            if existing is not None:
                return existing

            self.identity_map[key] = entity

        return entity

    def create_user(self, user: User) -> User:
        validate_user(user)

        try:
            cursor = self.db.connection.execute(
                "INSERT INTO users(name, email) VALUES (?, ?)",
                (user.name.strip(), user.email.strip().lower()),
            )
            self.db.connection.commit()
            user.id = cursor.lastrowid
            return self._remember(user)
        except sqlite3.IntegrityError as exc:
            self.db.connection.rollback()
            raise ORMError(f"User creation failed: {exc}") from exc

    def get_user(self, user_id: int) -> User:
        key = (User, user_id)

        if key in self.identity_map:
            return self.identity_map[key]

        row = self.db.connection.execute(
            "SELECT id, name, email FROM users WHERE id = ?",
            (user_id,),
        ).fetchone()

        if row is None:
            raise EntityNotFoundError(f"User {user_id} not found.")

        return self._remember(
            User(row["id"], row["name"], row["email"])
        )

    def create_post(self, post: Post) -> Post:
        validate_post(post)

        try:
            cursor = self.db.connection.execute(
                """
                INSERT INTO posts(user_id, title, content)
                VALUES (?, ?, ?)
                """,
                (post.user_id, post.title.strip(), post.content),
            )
            self.db.connection.commit()
            post.id = cursor.lastrowid
            return self._remember(post)
        except sqlite3.IntegrityError as exc:
            self.db.connection.rollback()
            raise ORMError(f"Post creation failed: {exc}") from exc

    def get_post(self, post_id: int) -> Post:
        key = (Post, post_id)

        if key in self.identity_map:
            return self.identity_map[key]

        row = self.db.connection.execute(
            """
            SELECT id, user_id, title, content
            FROM posts
            WHERE id = ?
            """,
            (post_id,),
        ).fetchone()

        if row is None:
            raise EntityNotFoundError(f"Post {post_id} not found.")

        return self._remember(
            Post(
                row["id"],
                row["user_id"],
                row["title"],
                row["content"],
            )
        )

    def add_comment(self, comment: Comment) -> Comment:
        if not comment.body.strip():
            raise ValidationError("Comment cannot be empty.")

        try:
            cursor = self.db.connection.execute(
                "INSERT INTO comments(post_id, body) VALUES (?, ?)",
                (comment.post_id, comment.body.strip()),
            )
            self.db.connection.commit()
            comment.id = cursor.lastrowid
            return self._remember(comment)
        except sqlite3.IntegrityError as exc:
            self.db.connection.rollback()
            raise ORMError(f"Comment creation failed: {exc}") from exc

    def get_comments(self, post_id: int) -> list[Comment]:
        rows = self.db.connection.execute(
            """
            SELECT id, post_id, body
            FROM comments
            WHERE post_id = ?
            ORDER BY id
            """,
            (post_id,),
        ).fetchall()

        return [
            self._remember(Comment(r["id"], r["post_id"], r["body"]))
            for r in rows
        ]

    def load_post_comments(self, post: Post) -> Post:
        if post.id is None:
            raise ValidationError("Post must be persisted first.")

        post.comments = self.get_comments(post.id)
        return post

    def add_tag(self, name: str) -> Tag:
        normalized = name.strip().lower()

        if not normalized:
            raise ValidationError("Tag cannot be empty.")

        self.db.connection.execute(
            "INSERT INTO tags(name) VALUES (?) ON CONFLICT(name) DO NOTHING",
            (normalized,),
        )
        self.db.connection.commit()

        row = self.db.connection.execute(
            "SELECT id, name FROM tags WHERE name = ?",
            (normalized,),
        ).fetchone()

        return self._remember(Tag(row["id"], row["name"]))

    def attach_tag(self, post_id: int, tag_id: int) -> None:
        try:
            self.db.connection.execute(
                """
                INSERT INTO post_tags(post_id, tag_id)
                VALUES (?, ?)
                """,
                (post_id, tag_id),
            )
            self.db.connection.commit()
        except sqlite3.IntegrityError as exc:
            self.db.connection.rollback()
            raise ORMError(f"Tag association failed: {exc}") from exc

    def posts_by_tag(self, tag_name: str) -> list[Post]:
        rows = self.db.connection.execute(
            """
            SELECT p.id, p.user_id, p.title, p.content
            FROM posts p
            JOIN post_tags pt ON pt.post_id = p.id
            JOIN tags t ON t.id = pt.tag_id
            WHERE t.name = ?
            ORDER BY p.id
            """,
            (tag_name.strip().lower(),),
        ).fetchall()

        return [
            self._remember(
                Post(r["id"], r["user_id"], r["title"], r["content"])
            )
            for r in rows
        ]

    def update_post_title(self, post_id: int, title: str) -> None:
        if not title.strip() or len(title) > 200:
            raise ValidationError("Invalid post title.")

        cursor = self.db.connection.execute(
            "UPDATE posts SET title = ? WHERE id = ?",
            (title.strip(), post_id),
        )

        if cursor.rowcount == 0:
            self.db.connection.rollback()
            raise EntityNotFoundError(f"Post {post_id} not found.")

        self.db.connection.commit()

        entity = self.identity_map.get((Post, post_id))
        if entity is not None:
            entity.title = title.strip()

    def delete_post(self, post_id: int) -> None:
        cursor = self.db.connection.execute(
            "DELETE FROM posts WHERE id = ?",
            (post_id,),
        )

        if cursor.rowcount == 0:
            self.db.connection.rollback()
            raise EntityNotFoundError(f"Post {post_id} not found.")

        self.db.connection.commit()

        self.identity_map.pop((Post, post_id), None)

    def transaction(self):
        return self.db.connection

    def clear_identity_map(self) -> None:
        self.identity_map.clear()


# ============================================================
# 6. QUERY AND REPORTING OPERATIONS
# ============================================================

def get_user_post_report(connection: sqlite3.Connection) -> list[dict]:
    rows = connection.execute(
        """
        SELECT
            u.id,
            u.name,
            COUNT(p.id) AS post_count
        FROM users u
        LEFT JOIN posts p ON p.user_id = u.id
        GROUP BY u.id, u.name
        ORDER BY post_count DESC, u.name
        """
    ).fetchall()

    return [dict(row) for row in rows]


# ============================================================
# 7. TRANSACTION DEMONSTRATION
# ============================================================

def demonstrate_rollback(session: Session, user_id: int) -> bool:
    connection = session.db.connection

    try:
        connection.execute("BEGIN")

        connection.execute(
            """
            INSERT INTO posts(user_id, title, content)
            VALUES (?, ?, ?)
            """,
            (user_id, "Temporary transaction", "This will be rolled back."),
        )

        raise RuntimeError("Simulated application failure")

    except RuntimeError:
        connection.rollback()
        return True


# ============================================================
# 8. EXECUTABLE DEMONSTRATION AND TESTS
# ============================================================

def main() -> None:
    with tempfile.TemporaryDirectory() as directory:
        database_path = str(Path(directory) / "orm_demo.db")

        database = Database(database_path)

        try:
            database.migrate()
            session = Session(database)

            print("ORM SYSTEM INITIALIZED")

            user = session.create_user(
                User(None, "Atul Pandey", "atul@example.com")
            )

            print("USER:", session.get_user(user.id))

            post = session.create_post(
                Post(
                    None,
                    user.id,
                    "Introduction to ORM",
                    "Understanding models, migrations and relations.",
                )
            )

            session.add_comment(
                Comment(None, post.id, "Excellent technical explanation.")
            )

            tag = session.add_tag("database")
            session.attach_tag(post.id, tag.id)

            session.load_post_comments(post)

            print("POST:", post.title)
            print("COMMENTS:", len(post.comments))

            # Identity-map verification.
            assert session.get_user(user.id) is user

            # Many-to-many relationship query.
            tagged_posts = session.posts_by_tag("database")
            assert len(tagged_posts) == 1

            print("TAGGED POSTS:", len(tagged_posts))

            # Update operation.
            session.update_post_title(
                post.id,
                "Advanced ORM Concepts",
            )

            assert session.get_post(post.id).title == (
                "Advanced ORM Concepts"
            )

            # Aggregation query.
            print("REPORT:", get_user_post_report(database.connection))

            # Transaction rollback.
            assert demonstrate_rollback(session, user.id)

            count = database.connection.execute(
                "SELECT COUNT(*) FROM posts"
            ).fetchone()[0]

            assert count == 1
            print("ROLLBACK VERIFIED")

            # Migration version verification.
            versions = database.connection.execute(
                "SELECT version FROM schema_migrations ORDER BY version"
            ).fetchall()

            print("MIGRATIONS:", [r["version"] for r in versions])

            # Validation test.
            try:
                session.create_user(User(None, "", "invalid"))
                raise AssertionError("Invalid user was accepted.")
            except ValidationError:
                print("VALIDATION VERIFIED")

            # Referential integrity test.
            try:
                session.create_post(
                    Post(None, 999999, "Invalid author", "Content")
                )
                raise AssertionError("Invalid foreign key was accepted.")
            except ORMError:
                print("FOREIGN KEY VALIDATION VERIFIED")

            # Delete and cascading relationship verification.
            session.delete_post(post.id)

            remaining = database.connection.execute(
                "SELECT COUNT(*) FROM comments"
            ).fetchone()[0]

            assert remaining == 0
            print("CASCADE DELETE VERIFIED")

            print("ALL ORM TESTS PASSED")

        finally:
            database.close()


if __name__ == "__main__":
    main()
