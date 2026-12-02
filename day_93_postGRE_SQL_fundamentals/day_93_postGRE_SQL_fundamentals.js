"use strict";

/*
 * PostgreSQL Fundamentals
 *
 * Node.js 18+
 *
 * Demonstrates:
 * - Relational database structures
 * - Tables, rows and columns
 * - Primary and foreign keys
 * - One-to-many and many-to-many relationships
 * - CRUD operations
 * - Joins and aggregation
 * - Referential integrity
 * - Transactions
 * - Asynchronous PostgreSQL access
 *
 * Optional dependency:
 * npm install pg
 *
 * Set DATABASE_URL to connect to PostgreSQL.
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

// ==========================================================
// 1. Domain errors
// ==========================================================

class DatabaseError extends Error {}
class ConstraintError extends DatabaseError {}
class NotFoundError extends DatabaseError {}
class TransactionError extends DatabaseError {}

// ==========================================================
// 2. Validation
// ==========================================================

const validateText = (value, field) => {
    if (typeof value !== "string" || value.trim().length === 0) {
        throw new ConstraintError(`${field} must be non-empty text.`);
    }

    return value.trim();
};

const validateEmail = (email) => {
    email = validateText(email, "Email").toLowerCase();

    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        throw new ConstraintError("Invalid email address.");
    }

    return email;
};

const validateCredits = (credits) => {
    if (!Number.isInteger(credits) || credits < 1 || credits > 10) {
        throw new ConstraintError("Credits must be between 1 and 10.");
    }

    return credits;
};

// ==========================================================
// 3. Event-driven relational database
// ==========================================================

class UniversityDatabase extends EventEmitter {

    constructor() {
        super();

        this.departments = new Map();
        this.students = new Map();
        this.courses = new Map();
        this.enrollments = new Map();

        this.emailIndex = new Map();
        this.courseNameIndex = new Map();

        this.sequence = {
            department: 1,
            student: 1,
            course: 1,
            enrollment: 1
        };
    }

    nextId(entity) {
        return this.sequence[entity]++;
    }

    addDepartment(name) {
        name = validateText(name, "Department name");

        const duplicate = [...this.departments.values()].some(
            item => item.name.toLowerCase() === name.toLowerCase()
        );

        if (duplicate) {
            throw new ConstraintError("Duplicate department.");
        }

        const department = Object.freeze({
            id: this.nextId("department"),
            name
        });

        this.departments.set(department.id, department);

        this.emit("departmentCreated", department);

        return department;
    }

    addStudent(name, email, departmentId) {
        name = validateText(name, "Student name");
        email = validateEmail(email);

        if (this.emailIndex.has(email)) {
            throw new ConstraintError("Email already registered.");
        }

        if (!this.departments.has(departmentId)) {
            throw new ConstraintError("Invalid department foreign key.");
        }

        const student = Object.freeze({
            id: this.nextId("student"),
            name,
            email,
            departmentId,
            createdAt: new Date().toISOString()
        });

        this.students.set(student.id, student);
        this.emailIndex.set(email, student.id);

        this.emit("studentCreated", student);

        return student;
    }

    addCourse(name, credits) {
        name = validateText(name, "Course name");
        validateCredits(credits);

        const key = name.toLowerCase();

        if (this.courseNameIndex.has(key)) {
            throw new ConstraintError("Course already exists.");
        }

        const course = Object.freeze({
            id: this.nextId("course"),
            name,
            credits
        });

        this.courses.set(course.id, course);
        this.courseNameIndex.set(key, course.id);

        this.emit("courseCreated", course);

        return course;
    }

    enroll(studentId, courseId) {
        if (!this.students.has(studentId)) {
            throw new ConstraintError("Student foreign key violation.");
        }

        if (!this.courses.has(courseId)) {
            throw new ConstraintError("Course foreign key violation.");
        }

        const duplicate = [...this.enrollments.values()].some(
            item =>
                item.studentId === studentId &&
                item.courseId === courseId
        );

        if (duplicate) {
            throw new ConstraintError("Duplicate enrollment.");
        }

        const enrollment = Object.freeze({
            id: this.nextId("enrollment"),
            studentId,
            courseId,
            grade: null,
            enrolledAt: new Date().toISOString()
        });

        this.enrollments.set(enrollment.id, enrollment);

        this.emit("enrollmentCreated", enrollment);

        return enrollment;
    }

    updateGrade(enrollmentId, grade) {
        if (!Number.isFinite(grade) || grade < 0 || grade > 100) {
            throw new ConstraintError("Grade must be between 0 and 100.");
        }

        const existing = this.enrollments.get(enrollmentId);

        if (!existing) {
            throw new NotFoundError("Enrollment not found.");
        }

        const updated = Object.freeze({
            ...existing,
            grade
        });

        this.enrollments.set(enrollmentId, updated);

        this.emit("gradeUpdated", updated);

        return updated;
    }

    deleteStudent(studentId) {
        const student = this.students.get(studentId);

        if (!student) {
            throw new NotFoundError("Student not found.");
        }

        const hasEnrollments = [...this.enrollments.values()].some(
            enrollment => enrollment.studentId === studentId
        );

        if (hasEnrollments) {
            throw new ConstraintError(
                "Student deletion restricted by foreign key."
            );
        }

        this.students.delete(studentId);
        this.emailIndex.delete(student.email);

        this.emit("studentDeleted", studentId);
    }

    // ======================================================
    // 4. Relational JOIN operations
    // ======================================================

    studentDepartmentJoin() {
        return [...this.students.values()].map(student => {
            const department = this.departments.get(
                student.departmentId
            );

            return {
                studentId: student.id,
                studentName: student.name,
                email: student.email,
                departmentName: department.name
            };
        });
    }

    enrollmentJoin() {
        return [...this.enrollments.values()].map(enrollment => {
            const student = this.students.get(enrollment.studentId);
            const course = this.courses.get(enrollment.courseId);

            return {
                enrollmentId: enrollment.id,
                student: student.name,
                course: course.name,
                credits: course.credits,
                grade: enrollment.grade
            };
        });
    }

    // ======================================================
    // 5. Aggregation
    // ======================================================

    departmentStatistics() {
        const statistics = new Map();

        for (const department of this.departments.values()) {
            statistics.set(department.id, {
                department: department.name,
                studentCount: 0
            });
        }

        for (const student of this.students.values()) {
            statistics.get(student.departmentId).studentCount++;
        }

        return [...statistics.values()];
    }

    courseStatistics() {
        const statistics = new Map();

        for (const course of this.courses.values()) {
            statistics.set(course.id, {
                course: course.name,
                enrollmentCount: 0,
                totalCredits: course.credits
            });
        }

        for (const enrollment of this.enrollments.values()) {
            statistics.get(enrollment.courseId).enrollmentCount++;
        }

        return [...statistics.values()];
    }

    // ======================================================
    // 6. Integrity verification
    // ======================================================

    verifyIntegrity() {
        for (const student of this.students.values()) {
            if (!this.departments.has(student.departmentId)) {
                throw new ConstraintError("Broken student foreign key.");
            }

            if (this.emailIndex.get(student.email) !== student.id) {
                throw new ConstraintError("Email index inconsistency.");
            }
        }

        const uniquePairs = new Set();

        for (const enrollment of this.enrollments.values()) {
            if (
                !this.students.has(enrollment.studentId) ||
                !this.courses.has(enrollment.courseId)
            ) {
                throw new ConstraintError("Broken enrollment foreign key.");
            }

            const key = `${enrollment.studentId}:${enrollment.courseId}`;

            if (uniquePairs.has(key)) {
                throw new ConstraintError("Duplicate enrollment detected.");
            }

            uniquePairs.add(key);
        }

        return true;
    }

    // ======================================================
    // 7. Atomic in-memory transaction
    // ======================================================

    async transaction(operation) {
        const snapshot = structuredClone({
            departments: this.departments,
            students: this.students,
            courses: this.courses,
            enrollments: this.enrollments,
            emailIndex: this.emailIndex,
            courseNameIndex: this.courseNameIndex,
            sequence: this.sequence
        });

        try {
            const result = await operation(this);

            this.verifyIntegrity();

            this.emit("transactionCommitted");

            return result;

        } catch (error) {
            this.departments = snapshot.departments;
            this.students = snapshot.students;
            this.courses = snapshot.courses;
            this.enrollments = snapshot.enrollments;
            this.emailIndex = snapshot.emailIndex;
            this.courseNameIndex = snapshot.courseNameIndex;
            this.sequence = snapshot.sequence;

            this.emit("transactionRolledBack", error);

            throw new TransactionError(
                `Transaction rolled back: ${error.message}`,
                { cause: error }
            );
        }
    }
}

// ==========================================================
// 8. Asynchronous PostgreSQL integration
// ==========================================================

async function runPostgreSQL() {
    const connectionString = process.env.DATABASE_URL;

    if (!connectionString) {
        console.log("\nPostgreSQL connection skipped.");
        console.log("Set DATABASE_URL to enable database access.");
        return;
    }

    let pool;

    try {
        const { Pool } = require("pg");

        pool = new Pool({
            connectionString,
            max: 5,
            connectionTimeoutMillis: 5000,
            idleTimeoutMillis: 10000,
            ssl: process.env.PGSSL === "true"
                ? { rejectUnauthorized: true }
                : undefined
        });

        const client = await pool.connect();

        try {
            await client.query("BEGIN");

            await client.query(`
                CREATE SCHEMA IF NOT EXISTS university
            `);

            await client.query(`
                CREATE TABLE IF NOT EXISTS university.departments (
                    department_id BIGINT GENERATED ALWAYS AS IDENTITY
                        PRIMARY KEY,
                    department_name VARCHAR(100) NOT NULL UNIQUE
                )
            `);

            await client.query(`
                CREATE TABLE IF NOT EXISTS university.students (
                    student_id BIGINT GENERATED ALWAYS AS IDENTITY
                        PRIMARY KEY,
                    student_name VARCHAR(150) NOT NULL,
                    email VARCHAR(255) NOT NULL UNIQUE,
                    department_id BIGINT NOT NULL
                        REFERENCES university.departments(department_id)
                        ON DELETE RESTRICT
                )
            `);

            await client.query(`
                CREATE TABLE IF NOT EXISTS university.courses (
                    course_id BIGINT GENERATED ALWAYS AS IDENTITY
                        PRIMARY KEY,
                    course_name VARCHAR(150) NOT NULL UNIQUE,
                    credits INTEGER NOT NULL
                        CHECK (credits BETWEEN 1 AND 10)
                )
            `);

            await client.query(`
                CREATE TABLE IF NOT EXISTS university.enrollments (
                    enrollment_id BIGINT GENERATED ALWAYS AS IDENTITY
                        PRIMARY KEY,
                    student_id BIGINT NOT NULL
                        REFERENCES university.students(student_id)
                        ON DELETE RESTRICT,
                    course_id BIGINT NOT NULL
                        REFERENCES university.courses(course_id)
                        ON DELETE RESTRICT,
                    grade NUMERIC(5,2)
                        CHECK (grade BETWEEN 0 AND 100),
                    UNIQUE (student_id, course_id)
                )
            `);

            const department = await client.query(
                `INSERT INTO university.departments (department_name)
                 VALUES ($1)
                 ON CONFLICT (department_name)
                 DO UPDATE SET department_name = EXCLUDED.department_name
                 RETURNING department_id`,
                ["Computer Science"]
            );

            const student = await client.query(
                `INSERT INTO university.students
                    (student_name, email, department_id)
                 VALUES ($1, $2, $3)
                 ON CONFLICT (email) DO NOTHING
                 RETURNING student_id`,
                [
                    "Aarav Sharma",
                    "aarav@example.com",
                    department.rows[0].department_id
                ]
            );

            await client.query("COMMIT");

            console.log(
                "PostgreSQL transaction committed.",
                student.rows[0] ?? "Student already exists."
            );

        } catch (error) {
            await client.query("ROLLBACK");
            throw error;
        } finally {
            client.release();
        }

    } catch (error) {
        console.error("PostgreSQL operation failed:", error.message);
        throw error;
    } finally {
        if (pool) {
            await pool.end();
        }
    }
}

// ==========================================================
// 9. Demonstration
// ==========================================================

async function main() {
    const database = new UniversityDatabase();

    // Event listeners provide an observable event-driven workflow.
    database.on("studentCreated", student => {
        console.log("EVENT: Student created:", student.name);
    });

    database.on("enrollmentCreated", enrollment => {
        console.log("EVENT: Enrollment created:", enrollment.id);
    });

    database.on("transactionCommitted", () => {
        console.log("EVENT: Transaction committed.");
    });

    database.on("transactionRolledBack", () => {
        console.log("EVENT: Transaction rolled back.");
    });

    console.log("\nPOSTGRESQL FUNDAMENTALS");
    console.log("=======================");

    const department = database.addDepartment("Computer Science");

    const student1 = database.addStudent(
        "Aarav Sharma",
        "aarav@example.com",
        department.id
    );

    const student2 = database.addStudent(
        "Meera Singh",
        "meera@example.com",
        department.id
    );

    const course1 = database.addCourse("Database Systems", 4);
    const course2 = database.addCourse("Data Structures", 3);

    await database.transaction(async db => {
        const first = db.enroll(student1.id, course1.id);
        db.updateGrade(first.id, 92.5);

        const second = db.enroll(student2.id, course1.id);
        db.updateGrade(second.id, 87);

        db.enroll(student1.id, course2.id);
    });

    console.log("\nSTUDENT-DEPARTMENT JOIN");
    console.table(database.studentDepartmentJoin());

    console.log("\nENROLLMENT JOIN");
    console.table(database.enrollmentJoin());

    console.log("\nDEPARTMENT AGGREGATION");
    console.table(database.departmentStatistics());

    console.log("\nCOURSE AGGREGATION");
    console.table(database.courseStatistics());

    console.log("\nINTEGRITY:", database.verifyIntegrity());

    // Unique constraint test.
    try {
        database.addStudent(
            "Duplicate Student",
            "aarav@example.com",
            department.id
        );
    } catch (error) {
        console.log("EXPECTED ERROR:", error.message);
    }

    // Foreign key test.
    try {
        database.enroll(999, course1.id);
    } catch (error) {
        console.log("EXPECTED ERROR:", error.message);
    }

    // Rollback test.
    const originalCount = database.courses.size;

    try {
        await database.transaction(async db => {
            db.addCourse("Temporary Course", 3);
            throw new Error("Simulated failure");
        });
    } catch (error) {
        console.log("ROLLBACK VERIFIED:", error.message);
    }

    if (database.courses.size !== originalCount) {
        throw new Error("Transaction rollback verification failed.");
    }

    console.log("\nIn-memory relational workflow completed.");

    await runPostgreSQL();
}

main().catch(error => {
    console.error("Application failure:", error);
    process.exitCode = 1;
});
