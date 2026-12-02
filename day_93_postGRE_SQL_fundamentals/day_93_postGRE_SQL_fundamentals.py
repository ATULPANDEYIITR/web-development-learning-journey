"""
PostgreSQL Fundamentals
Demonstrates relational databases, schemas, tables, rows, columns,
data types, primary keys, foreign keys, constraints, CRUD operations,
joins, aggregation, transactions, and referential integrity.

Requirements:
    Python 3.10+
    PostgreSQL database
    psycopg 3: pip install "psycopg[binary]"

Configure:
    Set DATABASE_URL as an environment variable.

Without DATABASE_URL, the script runs its standalone relational
database simulation using Python's standard library.
"""

from __future__ import annotations

import os
import sys
import logging
from dataclasses import dataclass
from decimal import Decimal
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s: %(message)s"
)
logger = logging.getLogger("postgresql_fundamentals")


# ============================================================
# 1. Relational database fundamentals
# ============================================================

@dataclass(frozen=True)
class Student:
    student_id: int
    name: str
    email: str
    department_id: int


@dataclass(frozen=True)
class Department:
    department_id: int
    department_name: str


@dataclass(frozen=True)
class Course:
    course_id: int
    course_name: str
    credits: int


@dataclass(frozen=True)
class Enrollment:
    enrollment_id: int
    student_id: int
    course_id: int
    grade: Optional[Decimal] = None


class DatabaseError(Exception):
    """Base exception for relational database operations."""


class ConstraintViolation(DatabaseError):
    """Raised when a database constraint is violated."""


class RecordNotFound(DatabaseError):
    """Raised when a requested record does not exist."""


# ============================================================
# 2. In-memory relational database
# ============================================================

class UniversityDatabase:

    def __init__(self):
        self.departments: dict[int, Department] = {}
        self.students: dict[int, Student] = {}
        self.courses: dict[int, Course] = {}
        self.enrollments: dict[int, Enrollment] = {}

        self.student_emails: set[str] = set()

        self.next_student_id = 1
        self.next_department_id = 1
        self.next_course_id = 1
        self.next_enrollment_id = 1

    @staticmethod
    def validate_text(value: str, field: str) -> str:
        if not isinstance(value, str):
            raise ConstraintViolation(f"{field} must be text.")

        value = value.strip()

        if not value:
            raise ConstraintViolation(f"{field} cannot be empty.")

        return value

    def add_department(self, name: str) -> Department:
        name = self.validate_text(name, "Department name")

        if any(
            department.department_name.casefold() == name.casefold()
            for department in self.departments.values()
        ):
            raise ConstraintViolation("Department already exists.")

        department = Department(
            self.next_department_id,
            name
        )

        self.departments[department.department_id] = department
        self.next_department_id += 1

        return department

    def add_student(
        self,
        name: str,
        email: str,
        department_id: int
    ) -> Student:

        name = self.validate_text(name, "Student name")
        email = self.validate_text(email, "Email").lower()

        if "@" not in email or "." not in email.split("@")[-1]:
            raise ConstraintViolation("Invalid email address.")

        if email in self.student_emails:
            raise ConstraintViolation("Email must be unique.")

        if department_id not in self.departments:
            raise ConstraintViolation(
                "Referenced department does not exist."
            )

        student = Student(
            self.next_student_id,
            name,
            email,
            department_id
        )

        self.students[student.student_id] = student
        self.student_emails.add(email)
        self.next_student_id += 1

        return student

    def add_course(self, name: str, credits: int) -> Course:
        name = self.validate_text(name, "Course name")

        if not isinstance(credits, int) or not 1 <= credits <= 10:
            raise ConstraintViolation(
                "Course credits must be between 1 and 10."
            )

        if any(
            course.course_name.casefold() == name.casefold()
            for course in self.courses.values()
        ):
            raise ConstraintViolation("Course already exists.")

        course = Course(
            self.next_course_id,
            name,
            credits
        )

        self.courses[course.course_id] = course
        self.next_course_id += 1

        return course

    def enroll_student(
        self,
        student_id: int,
        course_id: int
    ) -> Enrollment:

        if student_id not in self.students:
            raise ConstraintViolation("Student does not exist.")

        if course_id not in self.courses:
            raise ConstraintViolation("Course does not exist.")

        if any(
            enrollment.student_id == student_id
            and enrollment.course_id == course_id
            for enrollment in self.enrollments.values()
        ):
            raise ConstraintViolation(
                "Student is already enrolled in this course."
            )

        enrollment = Enrollment(
            self.next_enrollment_id,
            student_id,
            course_id
        )

        self.enrollments[enrollment.enrollment_id] = enrollment
        self.next_enrollment_id += 1

        return enrollment

    def update_grade(
        self,
        enrollment_id: int,
        grade: Decimal
    ) -> Enrollment:

        if enrollment_id not in self.enrollments:
            raise RecordNotFound("Enrollment not found.")

        grade = Decimal(str(grade))

        if not grade.is_finite() or not Decimal("0") <= grade <= Decimal("100"):
            raise ConstraintViolation("Grade must be between 0 and 100.")

        old = self.enrollments[enrollment_id]

        updated = Enrollment(
            old.enrollment_id,
            old.student_id,
            old.course_id,
            grade
        )

        self.enrollments[enrollment_id] = updated
        return updated

    def delete_student(self, student_id: int) -> None:
        if student_id not in self.students:
            raise RecordNotFound("Student not found.")

        # Simulates ON DELETE RESTRICT.
        if any(
            enrollment.student_id == student_id
            for enrollment in self.enrollments.values()
        ):
            raise ConstraintViolation(
                "Cannot delete a student with existing enrollments."
            )

        student = self.students.pop(student_id)
        self.student_emails.remove(student.email)

    # ========================================================
    # 3. Relational queries and joins
    # ========================================================

    def get_student_details(self) -> list[dict]:
        results = []

        for student in self.students.values():
            department = self.departments[student.department_id]

            results.append({
                "student_id": student.student_id,
                "student_name": student.name,
                "email": student.email,
                "department": department.department_name
            })

        return results

    def get_enrollment_report(self) -> list[dict]:
        results = []

        for enrollment in self.enrollments.values():
            student = self.students[enrollment.student_id]
            course = self.courses[enrollment.course_id]

            results.append({
                "student": student.name,
                "course": course.course_name,
                "credits": course.credits,
                "grade": enrollment.grade
            })

        return results

    def department_statistics(self) -> list[dict]:
        statistics = []

        for department in self.departments.values():
            members = [
                student
                for student in self.students.values()
                if student.department_id == department.department_id
            ]

            statistics.append({
                "department": department.department_name,
                "student_count": len(members)
            })

        return statistics

    # ========================================================
    # 4. Database integrity verification
    # ========================================================

    def verify_integrity(self) -> bool:

        for student in self.students.values():
            if student.department_id not in self.departments:
                raise ConstraintViolation("Broken student foreign key.")

        for enrollment in self.enrollments.values():
            if enrollment.student_id not in self.students:
                raise ConstraintViolation("Broken enrollment student key.")

            if enrollment.course_id not in self.courses:
                raise ConstraintViolation("Broken enrollment course key.")

        if len(self.student_emails) != len(self.students):
            raise ConstraintViolation("Email uniqueness index mismatch.")

        return True


# ============================================================
# 5. Transaction simulation
# ============================================================

class Transaction:

    def __init__(self, database: UniversityDatabase):
        self.database = database
        self.snapshot = None

    def __enter__(self):
        import copy
        self.snapshot = copy.deepcopy(self.database.__dict__)
        return self.database

    def __exit__(self, exc_type, exc_value, traceback):
        if exc_type is not None:
            self.database.__dict__.clear()
            self.database.__dict__.update(self.snapshot)
            logger.error("Transaction rolled back: %s", exc_value)
            return False

        self.database.verify_integrity()
        logger.info("Transaction committed.")
        return False


# ============================================================
# 6. PostgreSQL integration
# ============================================================

POSTGRESQL_SCHEMA = """
CREATE SCHEMA IF NOT EXISTS university;

CREATE TABLE IF NOT EXISTS university.departments (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE IF NOT EXISTS university.students (
    student_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    student_name VARCHAR(150) NOT NULL,
    email VARCHAR(255) NOT NULL UNIQUE,
    department_id BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_student_department
        FOREIGN KEY (department_id)
        REFERENCES university.departments(department_id)
        ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS university.courses (
    course_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    course_name VARCHAR(150) NOT NULL UNIQUE,
    credits INTEGER NOT NULL CHECK (credits BETWEEN 1 AND 10)
);

CREATE TABLE IF NOT EXISTS university.enrollments (
    enrollment_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    student_id BIGINT NOT NULL,
    course_id BIGINT NOT NULL,
    grade NUMERIC(5,2) CHECK (grade BETWEEN 0 AND 100),
    enrolled_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_enrollment_student
        FOREIGN KEY (student_id)
        REFERENCES university.students(student_id)
        ON DELETE RESTRICT,

    CONSTRAINT fk_enrollment_course
        FOREIGN KEY (course_id)
        REFERENCES university.courses(course_id)
        ON DELETE RESTRICT,

    CONSTRAINT uq_student_course
        UNIQUE (student_id, course_id)
);
"""


def run_postgresql():
    database_url = os.getenv("DATABASE_URL")

    if not database_url:
        logger.info("DATABASE_URL not configured; skipping PostgreSQL.")
        return

    try:
        import psycopg
    except ImportError:
        logger.error(
            'Install PostgreSQL driver using: pip install "psycopg[binary]"'
        )
        return

    # The connection URL must be supplied through a protected environment
    # variable, not embedded in source code.
    with psycopg.connect(database_url) as connection:
        with connection.cursor() as cursor:
            cursor.execute(POSTGRESQL_SCHEMA)

            cursor.execute("""
                INSERT INTO university.departments (department_name)
                VALUES (%s)
                ON CONFLICT (department_name) DO NOTHING
            """, ("Computer Science",))

            cursor.execute("""
                SELECT department_id
                FROM university.departments
                WHERE department_name = %s
            """, ("Computer Science",))

            department_id = cursor.fetchone()[0]

            cursor.execute("""
                INSERT INTO university.students
                    (student_name, email, department_id)
                VALUES (%s, %s, %s)
                ON CONFLICT (email) DO NOTHING
            """, ("Aarav Sharma", "aarav@example.com", department_id))

            cursor.execute("""
                SELECT student_id
                FROM university.students
                WHERE email = %s
            """, ("aarav@example.com",))

            student_id = cursor.fetchone()[0]

            cursor.execute("""
                INSERT INTO university.courses (course_name, credits)
                VALUES (%s, %s)
                ON CONFLICT (course_name) DO NOTHING
            """, ("Database Systems", 4))

            cursor.execute("""
                SELECT course_id
                FROM university.courses
                WHERE course_name = %s
            """, ("Database Systems",))

            course_id = cursor.fetchone()[0]

            cursor.execute("""
                INSERT INTO university.enrollments
                    (student_id, course_id, grade)
                VALUES (%s, %s, %s)
                ON CONFLICT (student_id, course_id)
                DO NOTHING
            """, (student_id, course_id, Decimal("92.50")))

            cursor.execute("""
                SELECT s.student_name,
                       d.department_name,
                       c.course_name,
                       e.grade
                FROM university.enrollments e
                JOIN university.students s
                    ON s.student_id = e.student_id
                JOIN university.departments d
                    ON d.department_id = s.department_id
                JOIN university.courses c
                    ON c.course_id = e.course_id
                WHERE s.student_id = %s
            """, (student_id,))

            for record in cursor.fetchall():
                logger.info("PostgreSQL enrollment: %s", record)


# ============================================================
# 7. Demonstration
# ============================================================

def main():

    database = UniversityDatabase()

    print("\nPOSTGRESQL FUNDAMENTALS")
    print("=" * 55)

    try:
        department = database.add_department("Computer Science")
        database.add_department("Information Technology")

        student1 = database.add_student(
            "Aarav Sharma",
            "aarav@example.com",
            department.department_id
        )

        student2 = database.add_student(
            "Meera Singh",
            "meera@example.com",
            department.department_id
        )

        course1 = database.add_course("Database Systems", 4)
        course2 = database.add_course("Data Structures", 3)

        with Transaction(database):
            enrollment1 = database.enroll_student(
                student1.student_id,
                course1.course_id
            )

            database.update_grade(
                enrollment1.enrollment_id,
                Decimal("92.50")
            )

            enrollment2 = database.enroll_student(
                student2.student_id,
                course1.course_id
            )

            database.update_grade(
                enrollment2.enrollment_id,
                Decimal("87.00")
            )

            database.enroll_student(
                student1.student_id,
                course2.course_id
            )

        print("\nSTUDENT RECORDS")
        for record in database.get_student_details():
            print(record)

        print("\nENROLLMENT JOIN")
        for record in database.get_enrollment_report():
            print(record)

        print("\nDEPARTMENT AGGREGATION")
        for record in database.department_statistics():
            print(record)

        print("\nINTEGRITY CHECK")
        print("Database integrity:", database.verify_integrity())

        print("\nPRIMARY KEY EXAMPLE")
        print("Student primary key:", student1.student_id)

        print("\nFOREIGN KEY EXAMPLE")
        print("Student department ID:", student1.department_id)

        print("\nCOMPOSITE UNIQUE KEY")
        print("Enrollment prevents duplicate student-course pairs.")

        # Demonstrate a constraint violation.
        try:
            database.add_student(
                "Invalid Student",
                "aarav@example.com",
                department.department_id
            )
        except ConstraintViolation as error:
            print("Expected validation error:", error)

        # Demonstrate transaction rollback.
        original_count = len(database.courses)

        try:
            with Transaction(database):
                database.add_course("Temporary Course", 3)
                raise RuntimeError("Simulated transaction failure.")
        except RuntimeError:
            pass

        assert len(database.courses) == original_count
        print("\nTransaction rollback verified.")

        # Demonstrate referential integrity.
        try:
            database.delete_student(student1.student_id)
        except ConstraintViolation as error:
            print("Expected deletion restriction:", error)

        print("\nAll demonstrations completed.")

        run_postgresql()

    except DatabaseError as error:
        logger.exception("Database operation failed: %s", error)
        sys.exit(1)


if __name__ == "__main__":
    main()
