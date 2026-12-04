"use strict";

/*
 * Advanced SQL: A relational analytics and query-processing model.
 *
 * Node.js implementation emphasizing:
 * - Map-based relational storage
 * - Hash joins
 * - Nested relational queries
 * - Common table expression materialization
 * - Window calculations
 * - Reusable views
 * - Asynchronous query execution
 * - Event-driven query auditing
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { EventEmitter } = require("node:events");
const { performance } = require("node:perf_hooks");
const assert = require("node:assert/strict");

class QueryError extends Error {
    constructor(message, code = "QUERY_ERROR") {
        super(message);
        this.name = "QueryError";
        this.code = code;
    }
}

class RelationalDatabase extends EventEmitter {
    constructor() {
        super();

        this.tables = new Map();
        this.views = new Map();
        this.queryCount = 0;
        this.activeQueries = 0;

        this.createTables();
        this.loadData();
        this.createViews();
    }

    createTables() {
        const tableNames = [
            "departments",
            "employees",
            "projects",
            "assignments",
            "salaryHistory"
        ];

        for (const name of tableNames) {
            this.tables.set(name, []);
        }
    }

    loadData() {
        this.tables.set("departments", [
            { id: 1, name: "Engineering", location: "Bangalore" },
            { id: 2, name: "Data Science", location: "Hyderabad" },
            { id: 3, name: "Finance", location: "Mumbai" },
            { id: 4, name: "Cybersecurity", location: "Delhi" },
            { id: 5, name: "Research", location: "Pune" }
        ]);

        this.tables.set("employees", [
            { id: 101, name: "Ananya", departmentId: 1, managerId: null, salary: 150000 },
            { id: 102, name: "Rahul", departmentId: 1, managerId: 101, salary: 110000 },
            { id: 103, name: "Priya", departmentId: 2, managerId: null, salary: 145000 },
            { id: 104, name: "Arjun", departmentId: 2, managerId: 103, salary: 95000 },
            { id: 105, name: "Neha", departmentId: 3, managerId: null, salary: 125000 },
            { id: 106, name: "Vikram", departmentId: 4, managerId: null, salary: 160000 },
            { id: 107, name: "Meera", departmentId: 1, managerId: 101, salary: 110000 },
            { id: 108, name: "Karan", departmentId: null, managerId: null, salary: 80000 }
        ]);

        this.tables.set("projects", [
            { id: 201, name: "Cloud Platform", departmentId: 1, budget: 500000 },
            { id: 202, name: "Predictive Analytics", departmentId: 2, budget: 350000 },
            { id: 203, name: "Financial Audit", departmentId: 3, budget: 200000 },
            { id: 204, name: "Threat Detection", departmentId: 4, budget: 450000 },
            { id: 205, name: "Quantum Research", departmentId: 5, budget: 600000 }
        ]);

        this.tables.set("assignments", [
            { employeeId: 101, projectId: 201, hours: 320 },
            { employeeId: 102, projectId: 201, hours: 250 },
            { employeeId: 107, projectId: 201, hours: 180 },
            { employeeId: 103, projectId: 202, hours: 400 },
            { employeeId: 104, projectId: 202, hours: 210 },
            { employeeId: 105, projectId: 203, hours: 160 },
            { employeeId: 106, projectId: 204, hours: 350 }
        ]);

        this.tables.set("salaryHistory", [
            { employeeId: 101, salary: 130000, year: 2022 },
            { employeeId: 101, salary: 150000, year: 2024 },
            { employeeId: 102, salary: 90000, year: 2022 },
            { employeeId: 102, salary: 110000, year: 2024 },
            { employeeId: 103, salary: 120000, year: 2022 },
            { employeeId: 103, salary: 145000, year: 2024 }
        ]);
    }

    table(name) {
        const result = this.tables.get(name);

        if (!result) {
            throw new QueryError(`Unknown table: ${name}`, "UNKNOWN_TABLE");
        }

        return result;
    }

    validateRows(rows, key) {
        if (!Array.isArray(rows)) {
            throw new QueryError("Expected an array of records.");
        }

        const identifiers = new Set();

        for (const row of rows) {
            if (!Number.isSafeInteger(row[key])) {
                throw new QueryError(`Invalid ${key} value.`);
            }

            if (identifiers.has(row[key])) {
                throw new QueryError(`Duplicate ${key}: ${row[key]}`);
            }

            identifiers.add(row[key]);
        }
    }

    hashJoin(leftRows, rightRows, leftKey, rightKey, type = "inner") {
        if (!["inner", "left"].includes(type)) {
            throw new QueryError("Unsupported join type.");
        }

        const index = new Map();

        for (const row of rightRows) {
            const key = row[rightKey];

            if (key === null || key === undefined) {
                continue;
            }

            if (!index.has(key)) {
                index.set(key, []);
            }

            index.get(key).push(row);
        }

        const result = [];

        for (const left of leftRows) {
            const key = left[leftKey];
            const matches = index.get(key) || [];

            if (matches.length === 0) {
                if (type === "left") {
                    result.push({
                        left,
                        right: null
                    });
                }
                continue;
            }

            for (const right of matches) {
                result.push({ left, right });
            }
        }

        return result;
    }

    innerJoinEmployees() {
        const joined = this.hashJoin(
            this.table("employees"),
            this.table("departments"),
            "departmentId",
            "id"
        );

        return joined.map(({ left, right }) => ({
            employee: left.name,
            department: right.name,
            salary: left.salary
        }));
    }

    leftJoinEmployees() {
        return this.hashJoin(
            this.table("employees"),
            this.table("departments"),
            "departmentId",
            "id",
            "left"
        ).map(({ left, right }) => ({
            employee: left.name,
            department: right?.name ?? "Unassigned"
        }));
    }

    multiTableJoin() {
        const employees = this.table("employees");
        const assignments = this.table("assignments");
        const projects = this.table("projects");

        const employeeAssignments = this.hashJoin(
            employees,
            assignments,
            "id",
            "employeeId"
        );

        const complete = this.hashJoin(
            employeeAssignments.map(item => ({
                employee: item.left,
                assignment: item.right
            })),
            projects,
            "assignment",
            "id"
        );

        // A composite join is more directly expressed using indexed maps.
        const projectIndex = new Map(
            projects.map(project => [project.id, project])
        );

        return employeeAssignments.map(({ left, right }) => {
            const project = projectIndex.get(right.projectId);

            if (!project) {
                throw new QueryError("Assignment references an unknown project.");
            }

            return {
                employee: left.name,
                project: project.name,
                hours: right.hours
            };
        });
    }

    scalarSubquery() {
        const employees = this.table("employees");

        const average =
            employees.reduce((sum, employee) => sum + employee.salary, 0)
            / employees.length;

        return employees.filter(employee => employee.salary > average);
    }

    correlatedSubquery() {
        const employees = this.table("employees");
        const departmentAverages = new Map();

        for (const employee of employees) {
            if (employee.departmentId === null) {
                continue;
            }

            const values = departmentAverages.get(employee.departmentId) || [];
            values.push(employee.salary);
            departmentAverages.set(employee.departmentId, values);
        }

        const averages = new Map();

        for (const [departmentId, salaries] of departmentAverages) {
            averages.set(
                departmentId,
                salaries.reduce((sum, value) => sum + value, 0) / salaries.length
            );
        }

        return employees.filter(employee =>
            employee.departmentId !== null &&
            employee.salary > averages.get(employee.departmentId)
        );
    }

    existsSubquery() {
        const assignments = this.table("assignments");
        const activeEmployeeIds = new Set(
            assignments.map(item => item.employeeId)
        );

        return this.table("employees").filter(
            employee => activeEmployeeIds.has(employee.id)
        );
    }

    notExistsSubquery() {
        const assigned = new Set(
            this.table("assignments").map(item => item.employeeId)
        );

        return this.table("employees").filter(
            employee => !assigned.has(employee.id)
        );
    }

    cteDepartmentStatistics() {
        // A CTE-like intermediate relation separates calculation from filtering.
        const departmentStats = new Map();

        for (const employee of this.table("employees")) {
            if (employee.departmentId === null) {
                continue;
            }

            const current = departmentStats.get(employee.departmentId) || {
                count: 0,
                total: 0
            };

            current.count++;
            current.total += employee.salary;

            departmentStats.set(employee.departmentId, current);
        }

        const materializedCTE = [...departmentStats.entries()].map(
            ([departmentId, value]) => ({
                departmentId,
                employeeCount: value.count,
                averageSalary: value.total / value.count
            })
        );

        return materializedCTE
            .filter(row => row.averageSalary > 100000)
            .map(row => {
                const department = this.table("departments").find(
                    item => item.id === row.departmentId
                );

                return {
                    department: department.name,
                    employeeCount: row.employeeCount,
                    averageSalary: row.averageSalary
                };
            });
    }

    windowFunctions() {
        const groups = new Map();

        for (const employee of this.table("employees")) {
            const key = employee.departmentId ?? "UNASSIGNED";

            if (!groups.has(key)) {
                groups.set(key, []);
            }

            groups.get(key).push(employee);
        }

        const output = [];

        for (const [departmentId, group] of groups) {
            const ordered = [...group].sort(
                (a, b) => b.salary - a.salary || a.id - b.id
            );

            let rank = 0;
            let denseRank = 0;
            let previousSalary = null;

            ordered.forEach((employee, index) => {
                if (employee.salary !== previousSalary) {
                    rank = index + 1;
                    denseRank++;
                    previousSalary = employee.salary;
                }

                const runningSalary = ordered
                    .slice(0, index + 1)
                    .reduce((sum, item) => sum + item.salary, 0);

                output.push({
                    employee: employee.name,
                    departmentId,
                    salary: employee.salary,
                    rowNumber: index + 1,
                    rank,
                    denseRank,
                    runningSalary
                });
            });
        }

        return output;
    }

    lagLead() {
        const ordered = [...this.table("employees")].sort(
            (a, b) => a.salary - b.salary || a.id - b.id
        );

        return ordered.map((employee, index) => ({
            employee: employee.name,
            salary: employee.salary,
            previousSalary: ordered[index - 1]?.salary ?? null,
            nextSalary: ordered[index + 1]?.salary ?? null
        }));
    }

    createViews() {
        this.views.set("employee_department_view", () => {
            const departments = new Map(
                this.table("departments").map(
                    department => [department.id, department]
                )
            );

            return this.table("employees").map(employee => ({
                employee: employee.name,
                salary: employee.salary,
                department:
                    departments.get(employee.departmentId)?.name ?? null
            }));
        });

        this.views.set("department_salary_view", () => {
            return this.cteDepartmentStatistics();
        });
    }

    queryView(name) {
        const view = this.views.get(name);

        if (!view) {
            throw new QueryError(`Unknown view: ${name}`);
        }

        // Views are evaluated against current underlying table data.
        return view();
    }

    async executeQuery(name, operation) {
        if (typeof operation !== "function") {
            throw new QueryError("Query must be a function.");
        }

        this.activeQueries++;

        const start = performance.now();

        this.emit("query:start", {
            name,
            activeQueries: this.activeQueries
        });

        try {
            // Yield to the event loop before executing the operation.
            await new Promise(resolve => setImmediate(resolve));

            const result = operation();

            if (!Array.isArray(result)) {
                throw new QueryError("Query did not return a relation.");
            }

            this.queryCount++;

            const durationMs = performance.now() - start;

            const event = {
                name,
                rowCount: result.length,
                durationMs: Number(durationMs.toFixed(3))
            };

            this.emit("query:success", event);

            return result;
        } catch (error) {
            this.emit("query:error", {
                name,
                message: error.message
            });

            throw error;
        } finally {
            this.activeQueries--;
        }
    }

    print(title, rows) {
        console.log(`\n${"=".repeat(70)}`);
        console.log(title);
        console.log("=".repeat(70));

        if (rows.length === 0) {
            console.log("No matching records.");
            return;
        }

        console.table(rows);
    }

    validate() {
        this.validateRows(this.table("employees"), "id");
        this.validateRows(this.table("departments"), "id");
        this.validateRows(this.table("projects"), "id");

        for (const employee of this.table("employees")) {
            if (!Number.isFinite(employee.salary) || employee.salary <= 0) {
                throw new QueryError("Employee salary must be positive.");
            }

            if (
                employee.departmentId !== null &&
                !this.table("departments").some(
                    department => department.id === employee.departmentId
                )
            ) {
                throw new QueryError("Invalid employee department.");
            }
        }

        for (const assignment of this.table("assignments")) {
            const employeeExists = this.table("employees").some(
                employee => employee.id === assignment.employeeId
            );

            const projectExists = this.table("projects").some(
                project => project.id === assignment.projectId
            );

            if (!employeeExists || !projectExists || assignment.hours < 0) {
                throw new QueryError("Invalid project assignment.");
            }
        }
    }

    runAssertions() {
        assert.equal(this.innerJoinEmployees().length, 7);
        assert.equal(this.leftJoinEmployees().length, 8);
        assert.equal(this.notExistsSubquery().length, 1);
        assert.equal(this.existsSubquery().length, 7);

        const windows = this.windowFunctions();

        assert.equal(windows.length, 8);

        const views = this.queryView("employee_department_view");

        assert.equal(views.length, 8);

        assert.throws(
            () => this.queryView("unknown_view"),
            QueryError
        );

        console.log("\nAll validation assertions passed.");
    }
}

async function main() {
    const database = new RelationalDatabase();

    database.on("query:start", event => {
        console.log(`\nExecuting: ${event.name}`);
    });

    database.on("query:success", event => {
        console.log(
            `Completed: ${event.rowCount} rows in ${event.durationMs} ms`
        );
    });

    database.on("query:error", event => {
        console.error(`Failed: ${event.name}: ${event.message}`);
    });

    database.validate();

    const operations = [
        ["INNER JOIN", () => database.innerJoinEmployees()],
        ["LEFT JOIN", () => database.leftJoinEmployees()],
        ["MULTI-TABLE JOIN", () => database.multiTableJoin()],
        ["SCALAR SUBQUERY", () => database.scalarSubquery()],
        ["CORRELATED SUBQUERY", () => database.correlatedSubquery()],
        ["EXISTS SUBQUERY", () => database.existsSubquery()],
        ["NOT EXISTS SUBQUERY", () => database.notExistsSubquery()],
        ["CTE DEPARTMENT STATISTICS", () => database.cteDepartmentStatistics()],
        ["WINDOW FUNCTIONS", () => database.windowFunctions()],
        ["LAG AND LEAD", () => database.lagLead()],
        ["EMPLOYEE VIEW", () => database.queryView("employee_department_view")],
        ["DEPARTMENT VIEW", () => database.queryView("department_salary_view")]
    ];

    for (const [name, operation] of operations) {
        const result = await database.executeQuery(name, operation);
        database.print(name, result);
    }

    database.runAssertions();

    console.log("\nExecution statistics:", {
        successfulQueries: database.queryCount,
        activeQueries: database.activeQueries
    });
}

main().catch(error => {
    console.error("Application failure:", error.message);
    process.exitCode = 1;
});
