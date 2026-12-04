/*
===============================================================================
ADVANCED SQL LAB
JOINs | Subqueries | CTEs | Window Functions | Views
===============================================================================

Database: PostgreSQL 15+
Domain: Enterprise workforce and project analytics

Execution:
Run the complete script in a PostgreSQL database using psql.

The script creates an isolated schema named advanced_sql_lab.
It can be executed again because existing objects in that schema are replaced.
*/

BEGIN;

DROP SCHEMA IF EXISTS advanced_sql_lab CASCADE;

CREATE SCHEMA advanced_sql_lab;

SET search_path TO advanced_sql_lab, public;


/* ============================================================================
   1. RELATIONAL DATA MODEL
   ============================================================================ */

CREATE TABLE departments (
    department_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    department_name VARCHAR(100) NOT NULL UNIQUE,
    location VARCHAR(100) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE employees (
    employee_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_name VARCHAR(120) NOT NULL,
    email VARCHAR(200) NOT NULL UNIQUE,
    department_id INTEGER REFERENCES departments(department_id),
    manager_id INTEGER REFERENCES employees(employee_id),
    salary NUMERIC(14, 2) NOT NULL CHECK (salary > 0),
    employment_status VARCHAR(20) NOT NULL DEFAULT 'ACTIVE'
        CHECK (employment_status IN ('ACTIVE', 'INACTIVE')),
    hire_date DATE NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE projects (
    project_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project_name VARCHAR(150) NOT NULL UNIQUE,
    department_id INTEGER NOT NULL
        REFERENCES departments(department_id),
    budget NUMERIC(16, 2) NOT NULL CHECK (budget >= 0),
    project_status VARCHAR(20) NOT NULL
        CHECK (project_status IN ('ACTIVE', 'COMPLETED', 'ON_HOLD')),
    start_date DATE NOT NULL
);

CREATE TABLE employee_projects (
    employee_id INTEGER NOT NULL
        REFERENCES employees(employee_id) ON DELETE CASCADE,
    project_id INTEGER NOT NULL
        REFERENCES projects(project_id) ON DELETE CASCADE,
    assigned_date DATE NOT NULL,
    hours_worked NUMERIC(10, 2) NOT NULL DEFAULT 0
        CHECK (hours_worked >= 0),
    PRIMARY KEY (employee_id, project_id)
);

CREATE TABLE salary_history (
    history_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_id INTEGER NOT NULL
        REFERENCES employees(employee_id) ON DELETE CASCADE,
    salary NUMERIC(14, 2) NOT NULL CHECK (salary > 0),
    effective_date DATE NOT NULL,
    UNIQUE(employee_id, effective_date)
);


/* ============================================================================
   2. SAMPLE DATA
   ============================================================================ */

INSERT INTO departments (
    department_name,
    location
)
VALUES
    ('Engineering', 'Bangalore'),
    ('Data Science', 'Hyderabad'),
    ('Finance', 'Mumbai'),
    ('Cybersecurity', 'Delhi'),
    ('Research', 'Pune');

INSERT INTO employees (
    employee_name,
    email,
    department_id,
    manager_id,
    salary,
    employment_status,
    hire_date
)
VALUES
    ('Ananya', 'ananya@example.com', 1, NULL, 150000, 'ACTIVE', '2020-01-15'),
    ('Rahul', 'rahul@example.com', 1, 1, 110000, 'ACTIVE', '2021-03-10'),
    ('Priya', 'priya@example.com', 2, NULL, 145000, 'ACTIVE', '2019-06-20'),
    ('Arjun', 'arjun@example.com', 2, 3, 95000, 'ACTIVE', '2022-02-11'),
    ('Neha', 'neha@example.com', 3, NULL, 125000, 'ACTIVE', '2020-08-01'),
    ('Vikram', 'vikram@example.com', 4, NULL, 160000, 'ACTIVE', '2018-04-12'),
    ('Meera', 'meera@example.com', 1, 1, 110000, 'ACTIVE', '2023-01-09'),
    ('Karan', 'karan@example.com', NULL, NULL, 80000, 'ACTIVE', '2024-05-01');

INSERT INTO projects (
    project_name,
    department_id,
    budget,
    project_status,
    start_date
)
VALUES
    ('Cloud Platform', 1, 500000, 'ACTIVE', '2024-01-01'),
    ('Predictive Analytics', 2, 350000, 'ACTIVE', '2024-01-15'),
    ('Financial Audit', 3, 200000, 'COMPLETED', '2024-01-10'),
    ('Threat Detection', 4, 450000, 'ACTIVE', '2024-01-20'),
    ('Quantum Research', 5, 600000, 'ON_HOLD', '2024-02-01');

INSERT INTO employee_projects (
    employee_id,
    project_id,
    assigned_date,
    hours_worked
)
VALUES
    (1, 1, '2024-01-01', 320),
    (2, 1, '2024-02-01', 250),
    (7, 1, '2024-03-01', 180),
    (3, 2, '2024-01-15', 400),
    (4, 2, '2024-02-15', 210),
    (5, 3, '2024-01-10', 160),
    (6, 4, '2024-01-20', 350);

INSERT INTO salary_history (
    employee_id,
    salary,
    effective_date
)
VALUES
    (1, 130000, '2022-01-01'),
    (1, 150000, '2024-01-01'),
    (2, 90000, '2022-01-01'),
    (2, 110000, '2024-01-01'),
    (3, 120000, '2022-01-01'),
    (3, 145000, '2024-01-01');


/* ============================================================================
   3. PERFORMANCE-ORIENTED INDEXES
   ============================================================================ */

CREATE INDEX idx_employees_department
    ON employees(department_id);

CREATE INDEX idx_employees_manager
    ON employees(manager_id);

CREATE INDEX idx_employees_salary
    ON employees(salary DESC);

CREATE INDEX idx_employees_status_department
    ON employees(employment_status, department_id);

CREATE INDEX idx_projects_department
    ON projects(department_id);

CREATE INDEX idx_employee_projects_project
    ON employee_projects(project_id);

CREATE INDEX idx_salary_history_employee_date
    ON salary_history(employee_id, effective_date DESC);


/* ============================================================================
   4. JOIN OPERATIONS
   ============================================================================ */

/*
INNER JOIN:
Returns only employees with a matching department.
*/

SELECT
    e.employee_id,
    e.employee_name,
    d.department_name,
    e.salary
FROM employees e
INNER JOIN departments d
    ON e.department_id = d.department_id
ORDER BY d.department_name, e.employee_name;


/*
LEFT JOIN:
Retains employees without a department.
*/

SELECT
    e.employee_name,
    COALESCE(d.department_name, 'Unassigned') AS department
FROM employees e
LEFT JOIN departments d
    ON e.department_id = d.department_id
ORDER BY e.employee_id;


/*
RIGHT JOIN:
Retains every department, including departments without employees.
*/

SELECT
    d.department_name,
    e.employee_name
FROM employees e
RIGHT JOIN departments d
    ON e.department_id = d.department_id
ORDER BY d.department_name, e.employee_name;


/*
FULL OUTER JOIN:
Retains unmatched rows from both relations.
*/

SELECT
    e.employee_name,
    d.department_name
FROM employees e
FULL OUTER JOIN departments d
    ON e.department_id = d.department_id
ORDER BY d.department_name NULLS LAST, e.employee_name;


/*
SELF JOIN:
An employee is related to another employee acting as a manager.
*/

SELECT
    employee.employee_name AS employee,
    COALESCE(manager.employee_name, 'No Manager') AS manager
FROM employees employee
LEFT JOIN employees manager
    ON employee.manager_id = manager.employee_id
ORDER BY employee.employee_id;


/*
MULTI-TABLE JOIN:
Combines employees, assignments, projects, and departments.
*/

SELECT
    e.employee_name,
    d.department_name,
    p.project_name,
    ep.hours_worked
FROM employees e
JOIN departments d
    ON e.department_id = d.department_id
JOIN employee_projects ep
    ON e.employee_id = ep.employee_id
JOIN projects p
    ON ep.project_id = p.project_id
ORDER BY e.employee_name;


/*
CROSS JOIN:
Generates every possible department-project pair.
Five departments multiplied by five projects produce 25 rows.
*/

SELECT
    d.department_name,
    p.project_name
FROM departments d
CROSS JOIN projects p
ORDER BY d.department_id, p.project_id;


/* ============================================================================
   5. SUBQUERIES
   ============================================================================ */

/*
Scalar subquery:
Compare employee salary with the organization-wide average.
*/

SELECT
    employee_name,
    salary
FROM employees
WHERE salary > (
    SELECT AVG(salary)
    FROM employees
)
ORDER BY salary DESC;


/*
Multi-row subquery:
Find employees belonging to departments with active projects.
*/

SELECT
    employee_name,
    department_id,
    salary
FROM employees
WHERE department_id IN (
    SELECT department_id
    FROM projects
    WHERE project_status = 'ACTIVE'
)
ORDER BY employee_name;


/*
Correlated subquery:
The inner query refers to the current outer employee.
*/

SELECT
    e.employee_name,
    d.department_name,
    e.salary
FROM employees e
JOIN departments d
    ON e.department_id = d.department_id
WHERE e.salary > (
    SELECT AVG(e2.salary)
    FROM employees e2
    WHERE e2.department_id = e.department_id
)
ORDER BY d.department_name;


/*
EXISTS:
Determine which departments contain employees.
*/

SELECT
    d.department_id,
    d.department_name
FROM departments d
WHERE EXISTS (
    SELECT 1
    FROM employees e
    WHERE e.department_id = d.department_id
)
ORDER BY d.department_id;


/*
NOT EXISTS:
Find departments without employees.
*/

SELECT
    d.department_id,
    d.department_name
FROM departments d
WHERE NOT EXISTS (
    SELECT 1
    FROM employees e
    WHERE e.department_id = d.department_id
);


/*
NOT EXISTS is safer than NOT IN when the subquery may contain NULL values.
*/

SELECT
    e.employee_name
FROM employees e
WHERE NOT EXISTS (
    SELECT 1
    FROM employee_projects ep
    WHERE ep.employee_id = e.employee_id
)
ORDER BY e.employee_id;


/* ============================================================================
   6. COMMON TABLE EXPRESSIONS
   ============================================================================ */

/*
A CTE defines a named intermediate relation for the duration of one statement.
*/

WITH department_statistics AS (
    SELECT
        department_id,
        COUNT(*) AS employee_count,
        SUM(salary) AS total_salary,
        AVG(salary) AS average_salary
    FROM employees
    WHERE department_id IS NOT NULL
    GROUP BY department_id
)
SELECT
    d.department_name,
    ds.employee_count,
    ds.total_salary,
    ROUND(ds.average_salary, 2) AS average_salary
FROM department_statistics ds
JOIN departments d
    ON ds.department_id = d.department_id
WHERE ds.average_salary > 100000
ORDER BY ds.average_salary DESC;


/*
Multiple CTEs:
Separate employee aggregation from project aggregation.
*/

WITH employee_totals AS (
    SELECT
        department_id,
        COUNT(*) AS employee_count,
        AVG(salary) AS average_salary
    FROM employees
    WHERE department_id IS NOT NULL
    GROUP BY department_id
),
project_totals AS (
    SELECT
        department_id,
        COUNT(*) AS project_count,
        SUM(budget) AS total_budget
    FROM projects
    GROUP BY department_id
)
SELECT
    d.department_name,
    COALESCE(et.employee_count, 0) AS employee_count,
    COALESCE(pt.project_count, 0) AS project_count,
    COALESCE(et.average_salary, 0) AS average_salary,
    COALESCE(pt.total_budget, 0) AS total_budget
FROM departments d
LEFT JOIN employee_totals et
    ON d.department_id = et.department_id
LEFT JOIN project_totals pt
    ON d.department_id = pt.department_id
ORDER BY d.department_id;


/*
Recursive CTE:
Traverse employee reporting relationships.
The depth restriction limits traversal.
*/

WITH RECURSIVE employee_hierarchy AS (
    SELECT
        employee_id,
        employee_name,
        manager_id,
        0 AS hierarchy_level,
        employee_name::TEXT AS reporting_path,
        ARRAY[employee_id] AS visited_ids
    FROM employees
    WHERE manager_id IS NULL

    UNION ALL

    SELECT
        e.employee_id,
        e.employee_name,
        e.manager_id,
        h.hierarchy_level + 1,
        h.reporting_path || ' -> ' || e.employee_name,
        h.visited_ids || e.employee_id
    FROM employees e
    JOIN employee_hierarchy h
        ON e.manager_id = h.employee_id
    WHERE h.hierarchy_level < 20
      AND NOT e.employee_id = ANY(h.visited_ids)
)
SELECT
    employee_id,
    employee_name,
    manager_id,
    hierarchy_level,
    reporting_path
FROM employee_hierarchy
ORDER BY hierarchy_level, employee_id;


/*
Recursive organizational path:
Find the management chain for each employee.
*/

WITH RECURSIVE management_chain AS (
    SELECT
        employee_id,
        employee_name,
        manager_id,
        0 AS depth
    FROM employees

    UNION ALL

    SELECT
        mc.employee_id,
        manager.employee_name,
        manager.manager_id,
        mc.depth + 1
    FROM management_chain mc
    JOIN employees manager
        ON mc.manager_id = manager.employee_id
    WHERE mc.manager_id IS NOT NULL
      AND mc.depth < 20
)
SELECT
    employee_id,
    employee_name AS reporting_to,
    depth
FROM management_chain
ORDER BY employee_id, depth;


/* ============================================================================
   7. WINDOW FUNCTIONS
   ============================================================================ */

/*
ROW_NUMBER:
Assign a unique sequential position within each department.

RANK:
Equal salaries share a rank, with gaps after ties.

DENSE_RANK:
Equal salaries share a rank without gaps.
*/

SELECT
    employee_id,
    employee_name,
    department_id,
    salary,

    ROW_NUMBER() OVER (
        PARTITION BY department_id
        ORDER BY salary DESC, employee_id
    ) AS row_number,

    RANK() OVER (
        PARTITION BY department_id
        ORDER BY salary DESC
    ) AS salary_rank,

    DENSE_RANK() OVER (
        PARTITION BY department_id
        ORDER BY salary DESC
    ) AS dense_salary_rank

FROM employees
ORDER BY department_id NULLS LAST, salary DESC;


/*
Top two employees in every department.
The ranking is calculated before filtering.
*/

WITH ranked_employees AS (
    SELECT
        employee_id,
        employee_name,
        department_id,
        salary,
        ROW_NUMBER() OVER (
            PARTITION BY department_id
            ORDER BY salary DESC, employee_id
        ) AS position
    FROM employees
    WHERE department_id IS NOT NULL
)
SELECT *
FROM ranked_employees
WHERE position <= 2
ORDER BY department_id, position;


/*
Running total:
The explicit ROWS frame defines row-by-row accumulation.
*/

SELECT
    employee_name,
    department_id,
    salary,
    SUM(salary) OVER (
        PARTITION BY department_id
        ORDER BY salary DESC, employee_id
        ROWS BETWEEN UNBOUNDED PRECEDING
        AND CURRENT ROW
    ) AS running_salary
FROM employees
ORDER BY department_id, salary DESC;


/*
Moving average:
Calculate the average salary of the current and two preceding employees.
*/

SELECT
    employee_name,
    department_id,
    salary,
    ROUND(
        AVG(salary) OVER (
            PARTITION BY department_id
            ORDER BY hire_date, employee_id
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    ) AS moving_average_salary
FROM employees
ORDER BY department_id, hire_date;


/*
LAG and LEAD:
Compare the salary with the previous and next row.
*/

SELECT
    employee_id,
    employee_name,
    salary,

    LAG(salary) OVER (
        ORDER BY salary, employee_id
    ) AS previous_salary,

    LEAD(salary) OVER (
        ORDER BY salary, employee_id
    ) AS next_salary,

    salary - LAG(salary) OVER (
        ORDER BY salary, employee_id
    ) AS salary_difference

FROM employees
ORDER BY salary, employee_id;


/*
FIRST_VALUE and LAST_VALUE:
Explicit window frames make LAST_VALUE return the last row
of the entire department partition.
*/

SELECT
    employee_name,
    department_id,
    salary,

    FIRST_VALUE(employee_name) OVER (
        PARTITION BY department_id
        ORDER BY salary DESC, employee_id
    ) AS highest_paid_employee,

    LAST_VALUE(employee_name) OVER (
        PARTITION BY department_id
        ORDER BY salary DESC, employee_id
        ROWS BETWEEN UNBOUNDED PRECEDING
        AND UNBOUNDED FOLLOWING
    ) AS lowest_paid_employee

FROM employees
ORDER BY department_id, salary DESC;


/*
NTILE:
Divide employees into four salary groups.
*/

SELECT
    employee_name,
    salary,
    NTILE(4) OVER (
        ORDER BY salary DESC
    ) AS salary_quartile
FROM employees
ORDER BY salary DESC;


/* ============================================================================
   8. VIEWS
   ============================================================================ */

/*
Standard view:
Stores a query definition rather than a separate copy of its result.
*/

CREATE VIEW employee_department_view AS
SELECT
    e.employee_id,
    e.employee_name,
    e.salary,
    e.department_id,
    d.department_name,
    d.location
FROM employees e
LEFT JOIN departments d
    ON e.department_id = d.department_id;


/*
Aggregation view:
Provides department-level analytical information.
*/

CREATE VIEW department_salary_summary AS
SELECT
    d.department_id,
    d.department_name,
    COUNT(e.employee_id) AS employee_count,
    COALESCE(SUM(e.salary), 0) AS total_salary,
    ROUND(COALESCE(AVG(e.salary), 0), 2) AS average_salary,
    MIN(e.salary) AS minimum_salary,
    MAX(e.salary) AS maximum_salary
FROM departments d
LEFT JOIN employees e
    ON d.department_id = e.department_id
GROUP BY
    d.department_id,
    d.department_name;


/*
Project utilization view.
*/

CREATE VIEW project_utilization_view AS
SELECT
    p.project_id,
    p.project_name,
    p.project_status,
    COUNT(ep.employee_id) AS assigned_employees,
    COALESCE(SUM(ep.hours_worked), 0) AS total_hours,
    p.budget
FROM projects p
LEFT JOIN employee_projects ep
    ON p.project_id = ep.project_id
GROUP BY
    p.project_id,
    p.project_name,
    p.project_status,
    p.budget;


/* Query the views. */

SELECT *
FROM employee_department_view
ORDER BY employee_id;

SELECT *
FROM department_salary_summary
ORDER BY average_salary DESC;

SELECT *
FROM project_utilization_view
ORDER BY total_hours DESC;


/* ============================================================================
   9. CONDITIONAL AGGREGATION AND ADVANCED REPORTING
   ============================================================================ */

SELECT
    d.department_name,
    COUNT(e.employee_id) AS total_employees,

    COUNT(*) FILTER (
        WHERE e.salary >= 120000
    ) AS high_salary_employees,

    COUNT(*) FILTER (
        WHERE e.salary < 100000
    ) AS lower_salary_employees,

    COUNT(*) FILTER (
        WHERE e.employment_status = 'ACTIVE'
    ) AS active_employees,

    ROUND(
        COALESCE(
            AVG(e.salary) FILTER (
                WHERE e.employment_status = 'ACTIVE'
            ),
            0
        ),
        2
    ) AS active_average_salary

FROM departments d
LEFT JOIN employees e
    ON d.department_id = e.department_id
GROUP BY d.department_id, d.department_name
ORDER BY d.department_name;


/*
GROUPING SETS:
Calculate departmental, status-level, and organization-level totals.
*/

SELECT
    department_id,
    employment_status,
    COUNT(*) AS employee_count,
    SUM(salary) AS total_salary
FROM employees
GROUP BY GROUPING SETS (
    (department_id),
    (employment_status),
    ()
)
ORDER BY department_id NULLS LAST, employment_status NULLS LAST;


/*
Salary changes using LAG over historical records.
*/

SELECT
    employee_id,
    effective_date,
    salary,
    LAG(salary) OVER (
        PARTITION BY employee_id
        ORDER BY effective_date
    ) AS previous_salary,
    salary - LAG(salary) OVER (
        PARTITION BY employee_id
        ORDER BY effective_date
    ) AS salary_change
FROM salary_history
ORDER BY employee_id, effective_date;


/* ============================================================================
   10. DATABASE FUNCTIONS
   ============================================================================ */

/*
Return employees earning above a supplied salary.
*/

CREATE OR REPLACE FUNCTION employees_above_salary(
    minimum_salary NUMERIC
)
RETURNS TABLE (
    employee_id INTEGER,
    employee_name VARCHAR,
    salary NUMERIC
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF minimum_salary IS NULL OR minimum_salary < 0 THEN
        RAISE EXCEPTION 'Salary threshold must be non-negative';
    END IF;

    RETURN QUERY
    SELECT
        e.employee_id,
        e.employee_name,
        e.salary
    FROM employees e
    WHERE e.salary >= minimum_salary
    ORDER BY e.salary DESC;
END;
$$;

SELECT *
FROM employees_above_salary(120000);


/*
Calculate a department's average salary.
*/

CREATE OR REPLACE FUNCTION department_average_salary(
    requested_department INTEGER
)
RETURNS NUMERIC
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    calculated_average NUMERIC;
BEGIN
    IF requested_department IS NULL THEN
        RAISE EXCEPTION 'Department ID cannot be NULL';
    END IF;

    SELECT AVG(e.salary)
    INTO calculated_average
    FROM employees e
    WHERE e.department_id = requested_department;

    RETURN calculated_average;
END;
$$;

SELECT
    department_name,
    department_average_salary(department_id) AS average_salary
FROM departments
ORDER BY department_id;


/* ============================================================================
   11. TRIGGERS AND AUDIT OPERATIONS
   ============================================================================ */

CREATE TABLE employee_salary_audit (
    audit_id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    employee_id INTEGER NOT NULL,
    old_salary NUMERIC(14, 2) NOT NULL,
    new_salary NUMERIC(14, 2) NOT NULL,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);


/*
The trigger records salary modifications.
*/

CREATE OR REPLACE FUNCTION record_salary_change()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.salary IS DISTINCT FROM NEW.salary THEN
        INSERT INTO employee_salary_audit (
            employee_id,
            old_salary,
            new_salary
        )
        VALUES (
            OLD.employee_id,
            OLD.salary,
            NEW.salary
        );
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_employee_salary_audit
AFTER UPDATE OF salary
ON employees
FOR EACH ROW
EXECUTE FUNCTION record_salary_change();


/* ============================================================================
   12. STORED PROCEDURE AND TRANSACTION PROCESSING
   ============================================================================ */

/*
The procedure changes a salary and records the corresponding historical
salary. Both operations execute within the caller's transaction.
*/

CREATE OR REPLACE PROCEDURE update_employee_salary(
    requested_employee INTEGER,
    requested_salary NUMERIC
)
LANGUAGE plpgsql
AS $$
DECLARE
    previous_salary NUMERIC;
BEGIN
    IF requested_employee IS NULL
       OR requested_salary IS NULL
       OR requested_salary <= 0 THEN
        RAISE EXCEPTION 'Invalid employee or salary input';
    END IF;

    SELECT salary
    INTO previous_salary
    FROM employees
    WHERE employee_id = requested_employee
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Employee % does not exist',
            requested_employee;
    END IF;

    IF previous_salary = requested_salary THEN
        RETURN;
    END IF;

    UPDATE employees
    SET salary = requested_salary
    WHERE employee_id = requested_employee;

    INSERT INTO salary_history (
        employee_id,
        salary,
        effective_date
    )
    VALUES (
        requested_employee,
        requested_salary,
        CURRENT_DATE
    )
    ON CONFLICT (employee_id, effective_date)
    DO UPDATE SET salary = EXCLUDED.salary;

END;
$$;


/*
Successful transaction.
*/

BEGIN;

CALL update_employee_salary(2, 115000);

COMMIT;


/*
Failure demonstration:
The invalid update is rolled back inside a savepoint.
The outer transaction remains usable.
*/

BEGIN;

SAVEPOINT invalid_salary_operation;

DO $$
BEGIN
    BEGIN
        CALL update_employee_salary(2, -5000);
    EXCEPTION
        WHEN OTHERS THEN
            RAISE NOTICE 'Rejected invalid salary: %', SQLERRM;
    END;
END;
$$;

ROLLBACK TO SAVEPOINT invalid_salary_operation;

COMMIT;


/* Retrieve audit history. */

SELECT *
FROM employee_salary_audit
ORDER BY changed_at DESC;


/* ============================================================================
   13. QUERY VALIDATION AND PERFORMANCE
   ============================================================================ */

/*
Inspect the execution plan.
EXPLAIN ANALYZE actually executes the query.
*/

EXPLAIN (ANALYZE, BUFFERS, VERBOSE)
SELECT
    e.employee_name,
    d.department_name,
    e.salary
FROM employees e
JOIN departments d
    ON e.department_id = d.department_id
WHERE e.salary > 100000
ORDER BY e.salary DESC;


/*
Validate relational integrity.
*/

SELECT
    COUNT(*) AS employee_count,
    COUNT(department_id) AS employees_with_departments,
    COUNT(*) FILTER (
        WHERE department_id IS NULL
    ) AS employees_without_departments,
    COUNT(DISTINCT department_id) AS represented_departments
FROM employees;


/*
Detect departments with unusually high average salaries.
*/

SELECT *
FROM department_salary_summary
WHERE average_salary > (
    SELECT AVG(average_salary)
    FROM department_salary_summary
    WHERE employee_count > 0
);


/*
Validate project assignment references.
Foreign keys prevent invalid references.
*/

SELECT
    ep.employee_id,
    ep.project_id,
    ep.hours_worked
FROM employee_projects ep
LEFT JOIN employees e
    ON ep.employee_id = e.employee_id
LEFT JOIN projects p
    ON ep.project_id = p.project_id
WHERE e.employee_id IS NULL
   OR p.project_id IS NULL;


/* ============================================================================
   14. REPORTING CTE: ORGANIZATION PERFORMANCE
   ============================================================================ */

WITH employee_metrics AS (
    SELECT
        department_id,
        COUNT(*) AS employee_count,
        AVG(salary) AS average_salary,
        SUM(salary) AS total_salary
    FROM employees
    WHERE employment_status = 'ACTIVE'
    GROUP BY department_id
),
project_metrics AS (
    SELECT
        department_id,
        COUNT(*) AS project_count,
        SUM(budget) AS total_project_budget
    FROM projects
    GROUP BY department_id
),
assignment_metrics AS (
    SELECT
        p.department_id,
        COUNT(ep.employee_id) AS assigned_employee_count,
        SUM(ep.hours_worked) AS total_hours
    FROM projects p
    LEFT JOIN employee_projects ep
        ON p.project_id = ep.project_id
    GROUP BY p.department_id
)
SELECT
    d.department_name,
    COALESCE(em.employee_count, 0) AS employees,
    ROUND(COALESCE(em.average_salary, 0), 2) AS average_salary,
    COALESCE(pm.project_count, 0) AS projects,
    COALESCE(pm.total_project_budget, 0) AS project_budget,
    COALESCE(am.assigned_employee_count, 0) AS assignments,
    COALESCE(am.total_hours, 0) AS project_hours
FROM departments d
LEFT JOIN employee_metrics em
    ON d.department_id = em.department_id
LEFT JOIN project_metrics pm
    ON d.department_id = pm.department_id
LEFT JOIN assignment_metrics am
    ON d.department_id = am.department_id
ORDER BY d.department_id;


/* ============================================================================
   15. DATABASE SECURITY
   ============================================================================ */

/*
A read-only reporting role can be created by a database administrator.
The following statements are intentionally separate from application
data manipulation and require appropriate database privileges.

Example administrative statements:

CREATE ROLE advanced_sql_reader NOLOGIN;
GRANT USAGE ON SCHEMA advanced_sql_lab TO advanced_sql_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA advanced_sql_lab
    TO advanced_sql_reader;

Parameterized application queries should be used for external input.
Do not concatenate untrusted input into SQL statements.
*/

COMMIT;


/* ============================================================================
   16. FINAL VERIFICATION
   ============================================================================ */

SET search_path TO advanced_sql_lab, public;

SELECT
    'departments' AS relation,
    COUNT(*) AS record_count
FROM departments

UNION ALL

SELECT
    'employees',
    COUNT(*)
FROM employees

UNION ALL

SELECT
    'projects',
    COUNT(*)
FROM projects

UNION ALL

SELECT
    'employee_projects',
    COUNT(*)
FROM employee_projects

UNION ALL

SELECT
    'salary_history',
    COUNT(*)
FROM salary_history

ORDER BY relation;


/*
Expected principal record counts after the successful salary update:

departments       5
employees         8
projects          5
employee_projects 7
salary_history    7

The invalid salary operation must not change employee salaries.
The successful update produces one audit record.
*/
