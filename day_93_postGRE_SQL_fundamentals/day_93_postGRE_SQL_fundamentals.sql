-- ============================================================
-- POSTGRESQL FUNDAMENTALS
-- Relational database design and implementation
--
-- Topics:
-- 1. Database schemas
-- 2. Tables, rows and columns
-- 3. PostgreSQL data types
-- 4. Primary keys
-- 5. Foreign keys
-- 6. Unique constraints
-- 7. Check constraints
-- 8. One-to-many relationships
-- 9. Many-to-many relationships
-- 10. INSERT, SELECT, UPDATE and DELETE
-- 11. INNER JOIN and LEFT JOIN
-- 12. GROUP BY and aggregate functions
-- 13. Indexes
-- 14. Views
-- 15. Functions and procedures
-- 16. Triggers
-- 17. Transactions
-- 18. Referential integrity
--
-- Execute using:
-- psql -U postgres -d postgres -f postgresql_fundamentals.sql
--
-- This script creates an independent schema named university.
-- ============================================================


-- ============================================================
-- 1. SCHEMA
-- ============================================================

CREATE SCHEMA IF NOT EXISTS university;

SET search_path TO university, public;


-- ============================================================
-- 2. DEPARTMENTS TABLE
-- One department can have multiple students.
-- ============================================================

CREATE TABLE IF NOT EXISTS departments (
    department_id BIGINT GENERATED ALWAYS AS IDENTITY,

    department_name VARCHAR(100) NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_departments
        PRIMARY KEY (department_id),

    CONSTRAINT uq_department_name
        UNIQUE (department_name),

    CONSTRAINT chk_department_name
        CHECK (length(trim(department_name)) > 0)
);


-- ============================================================
-- 3. STUDENTS TABLE
-- Primary key: student_id
-- Foreign key: department_id
--
-- Each student belongs to one department.
-- ============================================================

CREATE TABLE IF NOT EXISTS students (
    student_id BIGINT GENERATED ALWAYS AS IDENTITY,

    student_name VARCHAR(150) NOT NULL,

    email VARCHAR(255) NOT NULL,

    department_id BIGINT NOT NULL,

    enrollment_date DATE NOT NULL DEFAULT CURRENT_DATE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_students
        PRIMARY KEY (student_id),

    CONSTRAINT uq_student_email
        UNIQUE (email),

    CONSTRAINT chk_student_name
        CHECK (length(trim(student_name)) > 0),

    CONSTRAINT chk_student_email
        CHECK (
            email ~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        ),

    CONSTRAINT fk_student_department
        FOREIGN KEY (department_id)
        REFERENCES departments(department_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT
);


-- ============================================================
-- 4. COURSES TABLE
-- ============================================================

CREATE TABLE IF NOT EXISTS courses (
    course_id BIGINT GENERATED ALWAYS AS IDENTITY,

    course_name VARCHAR(150) NOT NULL,

    credits INTEGER NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_courses
        PRIMARY KEY (course_id),

    CONSTRAINT uq_course_name
        UNIQUE (course_name),

    CONSTRAINT chk_course_name
        CHECK (length(trim(course_name)) > 0),

    CONSTRAINT chk_course_credits
        CHECK (credits BETWEEN 1 AND 10)
);


-- ============================================================
-- 5. ENROLLMENTS TABLE
--
-- This table implements a many-to-many relationship:
--
-- Students <-> Enrollments <-> Courses
--
-- One student can enroll in many courses.
-- One course can have many students.
-- ============================================================

CREATE TABLE IF NOT EXISTS enrollments (
    enrollment_id BIGINT GENERATED ALWAYS AS IDENTITY,

    student_id BIGINT NOT NULL,

    course_id BIGINT NOT NULL,

    grade NUMERIC(5,2),

    enrolled_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT pk_enrollments
        PRIMARY KEY (enrollment_id),

    CONSTRAINT fk_enrollment_student
        FOREIGN KEY (student_id)
        REFERENCES students(student_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT fk_enrollment_course
        FOREIGN KEY (course_id)
        REFERENCES courses(course_id)
        ON UPDATE CASCADE
        ON DELETE RESTRICT,

    CONSTRAINT uq_student_course
        UNIQUE (student_id, course_id),

    CONSTRAINT chk_enrollment_grade
        CHECK (grade BETWEEN 0 AND 100)
);


-- ============================================================
-- 6. INDEXES
-- PostgreSQL automatically creates indexes for primary keys
-- and unique constraints.
--
-- Foreign keys do not automatically create indexes on the
-- referencing columns.
-- ============================================================

CREATE INDEX IF NOT EXISTS idx_students_department
    ON students(department_id);

CREATE INDEX IF NOT EXISTS idx_enrollments_student
    ON enrollments(student_id);

CREATE INDEX IF NOT EXISTS idx_enrollments_course
    ON enrollments(course_id);

CREATE INDEX IF NOT EXISTS idx_enrollments_grade
    ON enrollments(grade)
    WHERE grade IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_students_created_at
    ON students(created_at DESC);


-- ============================================================
-- 7. SAMPLE DATA
-- ON CONFLICT makes the inserts repeatable.
-- ============================================================

INSERT INTO departments (department_name)
VALUES
    ('Computer Science'),
    ('Information Technology'),
    ('Electronics Engineering')
ON CONFLICT (department_name) DO NOTHING;


INSERT INTO courses (course_name, credits)
VALUES
    ('Database Systems', 4),
    ('Data Structures', 3),
    ('Computer Networks', 4),
    ('Operating Systems', 4)
ON CONFLICT (course_name) DO NOTHING;


INSERT INTO students (
    student_name,
    email,
    department_id
)
SELECT
    sample.student_name,
    sample.email,
    department.department_id
FROM (
    VALUES
        ('Aarav Sharma', 'aarav@example.com', 'Computer Science'),
        ('Meera Singh', 'meera@example.com', 'Computer Science'),
        ('Rohan Verma', 'rohan@example.com', 'Information Technology'),
        ('Ananya Gupta', 'ananya@example.com', 'Electronics Engineering')
) AS sample(student_name, email, department_name)
JOIN departments department
    ON department.department_name = sample.department_name
ON CONFLICT (email) DO NOTHING;


-- ============================================================
-- 8. ENROLLMENT SAMPLE DATA
-- ============================================================

INSERT INTO enrollments (
    student_id,
    course_id,
    grade
)
SELECT
    student.student_id,
    course.course_id,
    sample.grade
FROM (
    VALUES
        ('aarav@example.com', 'Database Systems', 92.50::NUMERIC),
        ('aarav@example.com', 'Data Structures', 88.00::NUMERIC),
        ('meera@example.com', 'Database Systems', 87.00::NUMERIC),
        ('meera@example.com', 'Computer Networks', 91.00::NUMERIC),
        ('rohan@example.com', 'Operating Systems', NULL::NUMERIC),
        ('ananya@example.com', 'Computer Networks', 84.00::NUMERIC)
) AS sample(email, course_name, grade)
JOIN students student
    ON student.email = sample.email
JOIN courses course
    ON course.course_name = sample.course_name
ON CONFLICT (student_id, course_id) DO NOTHING;


-- ============================================================
-- 9. BASIC SELECT
-- ============================================================

SELECT *
FROM departments
ORDER BY department_id;

SELECT *
FROM students
ORDER BY student_id;

SELECT *
FROM courses
ORDER BY course_id;

SELECT *
FROM enrollments
ORDER BY enrollment_id;


-- ============================================================
-- 10. SELECT SPECIFIC COLUMNS
-- ============================================================

SELECT
    student_id,
    student_name,
    email
FROM students;


-- ============================================================
-- 11. WHERE FILTERING
-- ============================================================

SELECT *
FROM students
WHERE department_id = (
    SELECT department_id
    FROM departments
    WHERE department_name = 'Computer Science'
);


SELECT *
FROM enrollments
WHERE grade >= 90;


-- ============================================================
-- 12. INNER JOIN
-- Returns matching records from both tables.
-- ============================================================

SELECT
    s.student_id,
    s.student_name,
    s.email,
    d.department_name
FROM students s
INNER JOIN departments d
    ON s.department_id = d.department_id
ORDER BY s.student_id;


-- ============================================================
-- 13. THREE-TABLE JOIN
-- ============================================================

SELECT
    e.enrollment_id,
    s.student_name,
    c.course_name,
    c.credits,
    e.grade
FROM enrollments e
INNER JOIN students s
    ON e.student_id = s.student_id
INNER JOIN courses c
    ON e.course_id = c.course_id
ORDER BY s.student_name, c.course_name;


-- ============================================================
-- 14. LEFT JOIN
-- Includes departments with zero students.
-- ============================================================

SELECT
    d.department_name,
    s.student_id,
    s.student_name
FROM departments d
LEFT JOIN students s
    ON d.department_id = s.department_id
ORDER BY d.department_name;


-- ============================================================
-- 15. AGGREGATION
-- COUNT, AVG, MIN, MAX and SUM.
-- ============================================================

SELECT
    d.department_name,
    COUNT(s.student_id) AS total_students
FROM departments d
LEFT JOIN students s
    ON d.department_id = s.department_id
GROUP BY
    d.department_id,
    d.department_name
ORDER BY total_students DESC;


SELECT
    c.course_name,
    COUNT(e.enrollment_id) AS total_enrollments,
    ROUND(AVG(e.grade), 2) AS average_grade,
    MIN(e.grade) AS minimum_grade,
    MAX(e.grade) AS maximum_grade
FROM courses c
LEFT JOIN enrollments e
    ON c.course_id = e.course_id
GROUP BY
    c.course_id,
    c.course_name
ORDER BY c.course_name;


-- ============================================================
-- 16. HAVING
-- Filters aggregated groups.
-- ============================================================

SELECT
    c.course_name,
    COUNT(e.enrollment_id) AS enrollment_count
FROM courses c
JOIN enrollments e
    ON c.course_id = e.course_id
GROUP BY c.course_id, c.course_name
HAVING COUNT(e.enrollment_id) >= 2;


-- ============================================================
-- 17. SUBQUERY
-- ============================================================

SELECT
    student_name,
    email
FROM students
WHERE student_id IN (
    SELECT student_id
    FROM enrollments
    WHERE grade >= 90
);


-- ============================================================
-- 18. COMMON TABLE EXPRESSION
-- ============================================================

WITH student_performance AS (
    SELECT
        s.student_id,
        s.student_name,
        COUNT(e.enrollment_id) AS course_count,
        ROUND(AVG(e.grade), 2) AS average_grade
    FROM students s
    LEFT JOIN enrollments e
        ON s.student_id = e.student_id
    GROUP BY s.student_id, s.student_name
)
SELECT *
FROM student_performance
ORDER BY average_grade DESC NULLS LAST;


-- ============================================================
-- 19. VIEW
-- A view stores a reusable query definition.
-- ============================================================

CREATE OR REPLACE VIEW student_enrollment_view AS
SELECT
    s.student_id,
    s.student_name,
    s.email,
    d.department_name,
    c.course_name,
    c.credits,
    e.grade,
    e.enrolled_at
FROM students s
JOIN departments d
    ON s.department_id = d.department_id
LEFT JOIN enrollments e
    ON s.student_id = e.student_id
LEFT JOIN courses c
    ON e.course_id = c.course_id;


SELECT *
FROM student_enrollment_view;


-- ============================================================
-- 20. DATABASE FUNCTION
-- Returns the number of students in a department.
-- ============================================================

CREATE OR REPLACE FUNCTION get_department_student_count(
    p_department_id BIGINT
)
RETURNS BIGINT
LANGUAGE SQL
STABLE
AS $$
    SELECT COUNT(*)
    FROM students
    WHERE department_id = p_department_id;
$$;


SELECT
    department_name,
    get_department_student_count(department_id) AS student_count
FROM departments;


-- ============================================================
-- 21. PROCEDURE
-- Inserts a student using validated input.
-- ============================================================

CREATE OR REPLACE PROCEDURE register_student(
    p_name VARCHAR(150),
    p_email VARCHAR(255),
    p_department_id BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_name IS NULL OR length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Student name cannot be empty.';
    END IF;

    IF p_email IS NULL OR
       p_email !~* '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' THEN
        RAISE EXCEPTION 'Invalid email address.';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM departments
        WHERE department_id = p_department_id
    ) THEN
        RAISE EXCEPTION 'Department does not exist.';
    END IF;

    INSERT INTO students (
        student_name,
        email,
        department_id
    )
    VALUES (
        trim(p_name),
        lower(trim(p_email)),
        p_department_id
    );
END;
$$;


-- ============================================================
-- 22. TRIGGER FUNCTION
-- Records changes to student data.
-- ============================================================

CREATE TABLE IF NOT EXISTS student_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    student_id BIGINT NOT NULL,

    operation VARCHAR(10) NOT NULL,

    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    old_data JSONB,

    new_data JSONB
);


CREATE OR REPLACE FUNCTION audit_student_changes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN

        INSERT INTO student_audit (
            student_id,
            operation,
            new_data
        )
        VALUES (
            NEW.student_id,
            TG_OP,
            to_jsonb(NEW)
        );

        RETURN NEW;

    ELSIF TG_OP = 'UPDATE' THEN

        INSERT INTO student_audit (
            student_id,
            operation,
            old_data,
            new_data
        )
        VALUES (
            NEW.student_id,
            TG_OP,
            to_jsonb(OLD),
            to_jsonb(NEW)
        );

        RETURN NEW;

    ELSIF TG_OP = 'DELETE' THEN

        INSERT INTO student_audit (
            student_id,
            operation,
            old_data
        )
        VALUES (
            OLD.student_id,
            TG_OP,
            to_jsonb(OLD)
        );

        RETURN OLD;
    END IF;

    RETURN NULL;
END;
$$;


DROP TRIGGER IF EXISTS trg_student_audit ON students;

CREATE TRIGGER trg_student_audit
AFTER INSERT OR UPDATE OR DELETE
ON students
FOR EACH ROW
EXECUTE FUNCTION audit_student_changes();


-- ============================================================
-- 23. UPDATE
-- ============================================================

UPDATE enrollments
SET grade = 93.00
WHERE enrollment_id = (
    SELECT e.enrollment_id
    FROM enrollments e
    JOIN students s
        ON s.student_id = e.student_id
    JOIN courses c
        ON c.course_id = e.course_id
    WHERE s.email = 'aarav@example.com'
      AND c.course_name = 'Database Systems'
);


-- ============================================================
-- 24. TRANSACTION
-- Atomic operations use BEGIN, COMMIT and ROLLBACK.
-- ============================================================

BEGIN;

UPDATE enrollments
SET grade = 95.00
WHERE student_id = (
    SELECT student_id
    FROM students
    WHERE email = 'meera@example.com'
)
AND course_id = (
    SELECT course_id
    FROM courses
    WHERE course_name = 'Database Systems'
);

UPDATE enrollments
SET grade = 90.00
WHERE student_id = (
    SELECT student_id
    FROM students
    WHERE email = 'aarav@example.com'
)
AND course_id = (
    SELECT course_id
    FROM courses
    WHERE course_name = 'Data Structures'
);

COMMIT;


-- ============================================================
-- 25. TRANSACTION FAILURE DEMONSTRATION
--
-- This savepoint demonstrates partial transaction rollback.
-- ============================================================

BEGIN;

SAVEPOINT before_temporary_change;

UPDATE enrollments
SET grade = 99.00
WHERE student_id = (
    SELECT student_id
    FROM students
    WHERE email = 'aarav@example.com'
)
AND course_id = (
    SELECT course_id
    FROM courses
    WHERE course_name = 'Database Systems'
);

ROLLBACK TO SAVEPOINT before_temporary_change;

COMMIT;


-- ============================================================
-- 26. ELIGIBILITY QUERY
-- Students with at least one completed course and average
-- grade of 85 or more.
-- ============================================================

SELECT
    s.student_id,
    s.student_name,
    COUNT(e.enrollment_id) AS completed_courses,
    ROUND(AVG(e.grade), 2) AS average_grade
FROM students s
JOIN enrollments e
    ON s.student_id = e.student_id
WHERE e.grade IS NOT NULL
GROUP BY s.student_id, s.student_name
HAVING COUNT(e.enrollment_id) >= 1
   AND AVG(e.grade) >= 85;


-- ============================================================
-- 27. VALIDATION QUERIES
-- ============================================================

-- Find students with missing department references.
-- Foreign keys should make this result empty.

SELECT s.*
FROM students s
LEFT JOIN departments d
    ON s.department_id = d.department_id
WHERE d.department_id IS NULL;


-- Find enrollments with missing student or course references.

SELECT e.*
FROM enrollments e
LEFT JOIN students s
    ON e.student_id = s.student_id
LEFT JOIN courses c
    ON e.course_id = c.course_id
WHERE s.student_id IS NULL
   OR c.course_id IS NULL;


-- Find students without any enrollment.

SELECT
    s.student_id,
    s.student_name
FROM students s
LEFT JOIN enrollments e
    ON s.student_id = e.student_id
WHERE e.enrollment_id IS NULL;


-- ============================================================
-- 28. AUDIT REPORT
-- ============================================================

SELECT
    audit_id,
    student_id,
    operation,
    changed_at,
    old_data,
    new_data
FROM student_audit
ORDER BY audit_id;


-- ============================================================
-- 29. QUERY PERFORMANCE
-- EXPLAIN ANALYZE executes the query and reports its plan.
-- ============================================================

EXPLAIN ANALYZE
SELECT
    s.student_name,
    d.department_name
FROM students s
JOIN departments d
    ON s.department_id = d.department_id
WHERE s.email = 'aarav@example.com';


-- ============================================================
-- 30. DATABASE REPORT
-- ============================================================

SELECT
    (SELECT COUNT(*) FROM departments) AS departments,
    (SELECT COUNT(*) FROM students) AS students,
    (SELECT COUNT(*) FROM courses) AS courses,
    (SELECT COUNT(*) FROM enrollments) AS enrollments;


SELECT
    d.department_name,
    COUNT(DISTINCT s.student_id) AS student_count,
    COUNT(e.enrollment_id) AS enrollment_count,
    ROUND(AVG(e.grade), 2) AS average_grade
FROM departments d
LEFT JOIN students s
    ON d.department_id = s.department_id
LEFT JOIN enrollments e
    ON s.student_id = e.student_id
GROUP BY d.department_id, d.department_name
ORDER BY d.department_name;


-- ============================================================
-- 31. DATABASE OBJECT INSPECTION
-- ============================================================

SELECT
    table_schema,
    table_name,
    table_type
FROM information_schema.tables
WHERE table_schema = 'university'
ORDER BY table_name;


SELECT
    table_name,
    column_name,
    data_type,
    is_nullable
FROM information_schema.columns
WHERE table_schema = 'university'
ORDER BY table_name, ordinal_position;


SELECT
    tc.table_name,
    tc.constraint_name,
    tc.constraint_type
FROM information_schema.table_constraints tc
WHERE tc.constraint_schema = 'university'
ORDER BY tc.table_name, tc.constraint_type;


-- ============================================================
-- 32. FINAL DATABASE STATE
-- ============================================================

SELECT
    s.student_id,
    s.student_name,
    s.email,
    d.department_name,
    COUNT(e.enrollment_id) AS courses_enrolled
FROM students s
JOIN departments d
    ON s.department_id = d.department_id
LEFT JOIN enrollments e
    ON s.student_id = e.student_id
GROUP BY
    s.student_id,
    s.student_name,
    s.email,
    d.department_name
ORDER BY s.student_id;


-- ============================================================
-- END OF POSTGRESQL FUNDAMENTALS
-- ============================================================
