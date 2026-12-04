import java.util.*;
import java.util.stream.Collectors;

/*
 * Advanced SQL: Enterprise relational analytics.
 *
 * Java 17 implementation emphasizing:
 * - Immutable domain records
 * - Repository abstractions
 * - Generic hash joins
 * - Query service separation
 * - Department-level correlated calculations
 * - CTE-style analytical pipelines
 * - Window function semantics
 * - Reusable views
 * - Validation and custom exceptions
 */

public class AdvancedSQL {

    enum EmploymentStatus {
        ACTIVE,
        INACTIVE
    }

    record Department(
        int id,
        String name,
        String location
    ) {
        Department {
            if (id <= 0 || name == null || name.isBlank()) {
                throw new IllegalArgumentException("Invalid department.");
            }
        }
    }

    record Employee(
        int id,
        String name,
        int departmentId,
        Integer managerId,
        double salary,
        EmploymentStatus status
    ) {
        Employee {
            if (id <= 0 || name == null || name.isBlank()) {
                throw new IllegalArgumentException("Invalid employee.");
            }

            if (!Double.isFinite(salary) || salary <= 0) {
                throw new IllegalArgumentException("Salary must be positive.");
            }

            Objects.requireNonNull(status);
        }
    }

    record Project(
        int id,
        String name,
        int departmentId,
        double budget
    ) {
        Project {
            if (id <= 0 || name == null || name.isBlank()
                    || budget < 0 || !Double.isFinite(budget)) {
                throw new IllegalArgumentException("Invalid project.");
            }
        }
    }

    record Assignment(
        int employeeId,
        int projectId,
        double hours
    ) {
        Assignment {
            if (employeeId <= 0 || projectId <= 0
                    || hours < 0 || !Double.isFinite(hours)) {
                throw new IllegalArgumentException("Invalid assignment.");
            }
        }
    }

    record JoinRow(
        Employee employee,
        Department department
    ) {}

    record ProjectReport(
        String employee,
        String project,
        double hours
    ) {}

    record DepartmentStatistics(
        Department department,
        long employeeCount,
        double averageSalary,
        double totalSalary
    ) {}

    record WindowRow(
        String employee,
        int departmentId,
        double salary,
        int rowNumber,
        int rank,
        int denseRank,
        double runningSalary
    ) {}

    record QueryAudit(
        String queryName,
        int resultCount,
        long executionNanos
    ) {}

    static class QueryException extends RuntimeException {
        QueryException(String message) {
            super(message);
        }
    }

    interface Repository<T> {
        List<T> findAll();
    }

    static class InMemoryRepository<T> implements Repository<T> {
        private final List<T> records;

        InMemoryRepository(List<T> records) {
            this.records = List.copyOf(records);
        }

        @Override
        public List<T> findAll() {
            return records;
        }
    }

    static class DataStore {
        private final Repository<Department> departmentRepository;
        private final Repository<Employee> employeeRepository;
        private final Repository<Project> projectRepository;
        private final Repository<Assignment> assignmentRepository;

        DataStore() {
            departmentRepository = new InMemoryRepository<>(List.of(
                new Department(1, "Engineering", "Bangalore"),
                new Department(2, "Data Science", "Hyderabad"),
                new Department(3, "Finance", "Mumbai"),
                new Department(4, "Cybersecurity", "Delhi"),
                new Department(5, "Research", "Pune")
            ));

            employeeRepository = new InMemoryRepository<>(List.of(
                new Employee(101, "Ananya", 1, null, 150000, EmploymentStatus.ACTIVE),
                new Employee(102, "Rahul", 1, 101, 110000, EmploymentStatus.ACTIVE),
                new Employee(103, "Priya", 2, null, 145000, EmploymentStatus.ACTIVE),
                new Employee(104, "Arjun", 2, 103, 95000, EmploymentStatus.ACTIVE),
                new Employee(105, "Neha", 3, null, 125000, EmploymentStatus.ACTIVE),
                new Employee(106, "Vikram", 4, null, 160000, EmploymentStatus.ACTIVE),
                new Employee(107, "Meera", 1, 101, 110000, EmploymentStatus.ACTIVE),
                new Employee(108, "Karan", 0, null, 80000, EmploymentStatus.ACTIVE)
            ));

            projectRepository = new InMemoryRepository<>(List.of(
                new Project(201, "Cloud Platform", 1, 500000),
                new Project(202, "Predictive Analytics", 2, 350000),
                new Project(203, "Financial Audit", 3, 200000),
                new Project(204, "Threat Detection", 4, 450000),
                new Project(205, "Quantum Research", 5, 600000)
            ));

            assignmentRepository = new InMemoryRepository<>(List.of(
                new Assignment(101, 201, 320),
                new Assignment(102, 201, 250),
                new Assignment(107, 201, 180),
                new Assignment(103, 202, 400),
                new Assignment(104, 202, 210),
                new Assignment(105, 203, 160),
                new Assignment(106, 204, 350)
            ));

            validateRelationships();
        }

        List<Department> departments() {
            return departmentRepository.findAll();
        }

        List<Employee> employees() {
            return employeeRepository.findAll();
        }

        List<Project> projects() {
            return projectRepository.findAll();
        }

        List<Assignment> assignments() {
            return assignmentRepository.findAll();
        }

        private void validateRelationships() {
            Set<Integer> departmentIds = departments().stream()
                .map(Department::id)
                .collect(Collectors.toSet());

            Set<Integer> employeeIds = employees().stream()
                .map(Employee::id)
                .collect(Collectors.toSet());

            Set<Integer> projectIds = projects().stream()
                .map(Project::id)
                .collect(Collectors.toSet());

            for (Employee employee : employees()) {
                if (employee.departmentId() != 0
                        && !departmentIds.contains(employee.departmentId())) {
                    throw new QueryException("Unknown employee department.");
                }

                if (employee.managerId() != null
                        && !employeeIds.contains(employee.managerId())) {
                    throw new QueryException("Unknown employee manager.");
                }
            }

            for (Project project : projects()) {
                if (!departmentIds.contains(project.departmentId())) {
                    throw new QueryException("Unknown project department.");
                }
            }

            Set<String> assignmentKeys = new HashSet<>();

            for (Assignment assignment : assignments()) {
                if (!employeeIds.contains(assignment.employeeId())
                        || !projectIds.contains(assignment.projectId())) {
                    throw new QueryException("Invalid project assignment.");
                }

                String key = assignment.employeeId() + ":" + assignment.projectId();

                if (!assignmentKeys.add(key)) {
                    throw new QueryException("Duplicate employee-project assignment.");
                }
            }
        }
    }

    static class QueryService {
        private final DataStore store;
        private final List<QueryAudit> auditLog = new ArrayList<>();

        QueryService(DataStore store) {
            this.store = Objects.requireNonNull(store);
        }

        <L, R, K> List<Map.Entry<L, R>> hashJoin(
                List<L> left,
                List<R> right,
                java.util.function.Function<L, K> leftKey,
                java.util.function.Function<R, K> rightKey
        ) {
            Map<K, List<R>> index = right.stream().collect(
                Collectors.groupingBy(rightKey)
            );

            List<Map.Entry<L, R>> result = new ArrayList<>();

            for (L leftRow : left) {
                K key = leftKey.apply(leftRow);

                for (R rightRow : index.getOrDefault(key, List.of())) {
                    result.add(Map.entry(leftRow, rightRow));
                }
            }

            return result;
        }

        List<JoinRow> innerJoin() {
            return hashJoin(
                store.employees().stream()
                    .filter(e -> e.departmentId() != 0)
                    .toList(),
                store.departments(),
                Employee::departmentId,
                Department::id
            ).stream()
                .map(pair -> new JoinRow(pair.getKey(), pair.getValue()))
                .toList();
        }

        List<JoinRow> leftJoin() {
            Map<Integer, Department> index = store.departments().stream()
                .collect(Collectors.toMap(
                    Department::id,
                    department -> department
                ));

            return store.employees().stream()
                .map(employee -> new JoinRow(
                    employee,
                    index.get(employee.departmentId())
                ))
                .toList();
        }

        List<ProjectReport> multiTableJoin() {
            Map<Integer, Employee> employeeIndex = store.employees().stream()
                .collect(Collectors.toMap(Employee::id, e -> e));

            Map<Integer, Project> projectIndex = store.projects().stream()
                .collect(Collectors.toMap(Project::id, p -> p));

            return store.assignments().stream()
                .map(assignment -> {
                    Employee employee = employeeIndex.get(assignment.employeeId());
                    Project project = projectIndex.get(assignment.projectId());

                    if (employee == null || project == null) {
                        throw new QueryException("Broken assignment relationship.");
                    }

                    return new ProjectReport(
                        employee.name(),
                        project.name(),
                        assignment.hours()
                    );
                })
                .toList();
        }

        double organizationAverage() {
            return store.employees().stream()
                .mapToDouble(Employee::salary)
                .average()
                .orElseThrow(() -> new QueryException("Empty employee relation."));
        }

        List<Employee> scalarSubquery() {
            double average = organizationAverage();

            return store.employees().stream()
                .filter(employee -> employee.salary() > average)
                .sorted(Comparator.comparingDouble(Employee::salary).reversed())
                .toList();
        }

        List<Employee> correlatedSubquery() {
            Map<Integer, Double> departmentAverages = store.employees().stream()
                .filter(employee -> employee.departmentId() != 0)
                .collect(Collectors.groupingBy(
                    Employee::departmentId,
                    Collectors.averagingDouble(Employee::salary)
                ));

            return store.employees().stream()
                .filter(employee -> employee.departmentId() != 0)
                .filter(employee -> employee.salary() >
                    departmentAverages.get(employee.departmentId()))
                .toList();
        }

        List<Department> existsSubquery() {
            Set<Integer> assignedEmployees = store.assignments().stream()
                .map(Assignment::employeeId)
                .collect(Collectors.toSet());

            Set<Integer> assignedDepartments = store.employees().stream()
                .filter(employee -> assignedEmployees.contains(employee.id()))
                .map(Employee::departmentId)
                .collect(Collectors.toSet());

            return store.departments().stream()
                .filter(department -> assignedDepartments.contains(department.id()))
                .toList();
        }

        List<Department> notExistsSubquery() {
            Set<Integer> occupiedDepartments = store.employees().stream()
                .map(Employee::departmentId)
                .collect(Collectors.toSet());

            return store.departments().stream()
                .filter(department -> !occupiedDepartments.contains(department.id()))
                .toList();
        }

        // CTE-style intermediate relation.
        List<DepartmentStatistics> departmentCTE() {
            Map<Integer, List<Employee>> grouped = store.employees().stream()
                .filter(employee -> employee.departmentId() != 0)
                .collect(Collectors.groupingBy(Employee::departmentId));

            Map<Integer, Department> departmentIndex = store.departments().stream()
                .collect(Collectors.toMap(Department::id, d -> d));

            List<DepartmentStatistics> materialized = grouped.entrySet().stream()
                .map(entry -> {
                    List<Employee> employees = entry.getValue();

                    double total = employees.stream()
                        .mapToDouble(Employee::salary)
                        .sum();

                    double average = total / employees.size();

                    return new DepartmentStatistics(
                        departmentIndex.get(entry.getKey()),
                        employees.size(),
                        average,
                        total
                    );
                })
                .toList();

            return materialized.stream()
                .filter(stat -> stat.averageSalary() > 100000)
                .sorted(Comparator.comparingDouble(
                    DepartmentStatistics::averageSalary
                ).reversed())
                .toList();
        }

        // RANK, DENSE_RANK, ROW_NUMBER and running SUM.
        List<WindowRow> windowFunctions() {
            Map<Integer, List<Employee>> partitions = store.employees().stream()
                .collect(Collectors.groupingBy(Employee::departmentId));

            List<WindowRow> result = new ArrayList<>();

            for (Map.Entry<Integer, List<Employee>> partition :
                    partitions.entrySet()) {

                List<Employee> ordered = partition.getValue().stream()
                    .sorted(
                        Comparator.comparingDouble(Employee::salary)
                            .reversed()
                            .thenComparingInt(Employee::id)
                    )
                    .toList();

                int rowNumber = 0;
                int rank = 0;
                int denseRank = 0;
                double runningSalary = 0;
                Double previousSalary = null;

                for (Employee employee : ordered) {
                    rowNumber++;

                    if (previousSalary == null ||
                            Double.compare(
                                previousSalary,
                                employee.salary()
                            ) != 0) {
                        rank = rowNumber;
                        denseRank++;
                        previousSalary = employee.salary();
                    }

                    runningSalary += employee.salary();

                    result.add(new WindowRow(
                        employee.name(),
                        partition.getKey(),
                        employee.salary(),
                        rowNumber,
                        rank,
                        denseRank,
                        runningSalary
                    ));
                }
            }

            return result.stream()
                .sorted(
                    Comparator.comparingInt(WindowRow::departmentId)
                        .thenComparingInt(WindowRow::rowNumber)
                )
                .toList();
        }

        List<WindowRow> topNPerDepartment(int limit) {
            if (limit < 1 || limit > 100) {
                throw new IllegalArgumentException("Invalid ranking limit.");
            }

            return windowFunctions().stream()
                .filter(row -> row.rowNumber() <= limit)
                .toList();
        }

        // A view is represented as a reusable read-only query.
        List<DepartmentStatistics> departmentView() {
            Map<Integer, List<Employee>> groups = store.employees().stream()
                .filter(e -> e.departmentId() != 0)
                .collect(Collectors.groupingBy(Employee::departmentId));

            return store.departments().stream()
                .map(department -> {
                    List<Employee> employees = groups.getOrDefault(
                        department.id(),
                        List.of()
                    );

                    double total = employees.stream()
                        .mapToDouble(Employee::salary)
                        .sum();

                    double average = employees.isEmpty()
                        ? 0
                        : total / employees.size();

                    return new DepartmentStatistics(
                        department,
                        employees.size(),
                        average,
                        total
                    );
                })
                .toList();
        }

        <T> T audited(String name, java.util.function.Supplier<T> operation) {
            long start = System.nanoTime();

            try {
                return operation.get();
            } finally {
                long elapsed = System.nanoTime() - start;

                auditLog.add(new QueryAudit(
                    name,
                    0,
                    elapsed
                ));
            }
        }

        List<QueryAudit> auditLog() {
            return List.copyOf(auditLog);
        }
    }

    static void printEmployees(String title, List<Employee> employees) {
        System.out.println("\n" + title);
        System.out.println("-".repeat(65));

        employees.forEach(employee ->
            System.out.printf(
                "%-12s %-12d %12.2f%n",
                employee.name(),
                employee.departmentId(),
                employee.salary()
            )
        );
    }

    static void printDepartments(
            String title,
            List<DepartmentStatistics> statistics
    ) {
        System.out.println("\n" + title);
        System.out.println("-".repeat(85));

        statistics.forEach(stat ->
            System.out.printf(
                "%-20s %8d %14.2f %14.2f%n",
                stat.department().name(),
                stat.employeeCount(),
                stat.averageSalary(),
                stat.totalSalary()
            )
        );
    }

    static void printWindows(List<WindowRow> rows) {
        System.out.println("\nWINDOW FUNCTIONS");
        System.out.println("-".repeat(90));

        rows.forEach(row ->
            System.out.printf(
                "%-12s %5d %12.2f %5d %5d %5d %12.2f%n",
                row.employee(),
                row.departmentId(),
                row.salary(),
                row.rowNumber(),
                row.rank(),
                row.denseRank(),
                row.runningSalary()
            )
        );
    }

    static void runTests(QueryService service) {
        if (service.innerJoin().size() != 7) {
            throw new AssertionError("INNER JOIN failed.");
        }

        if (service.leftJoin().size() != 8) {
            throw new AssertionError("LEFT JOIN failed.");
        }

        if (service.windowFunctions().size() != 8) {
            throw new AssertionError("Window function failed.");
        }

        if (service.departmentView().size() != 5) {
            throw new AssertionError("View failed.");
        }

        if (service.notExistsSubquery().size() != 1) {
            throw new AssertionError("NOT EXISTS failed.");
        }

        try {
            service.topNPerDepartment(0);
            throw new AssertionError("Invalid ranking limit accepted.");
        } catch (IllegalArgumentException expected) {
            System.out.println("Invalid input correctly rejected.");
        }

        System.out.println("All Java 17 validation tests passed.");
    }

    public static void main(String[] args) {
        try {
            DataStore store = new DataStore();
            QueryService service = new QueryService(store);

            System.out.println("ADVANCED SQL ENTERPRISE ANALYTICS");

            List<JoinRow> innerJoin = service.audited(
                "INNER JOIN",
                service::innerJoin
            );

            System.out.println("\nINNER JOIN");
            innerJoin.forEach(row ->
                System.out.printf(
                    "%-12s %-20s %12.2f%n",
                    row.employee().name(),
                    row.department().name(),
                    row.employee().salary()
                )
            );

            printEmployees(
                "SCALAR SUBQUERY",
                service.scalarSubquery()
            );

            printEmployees(
                "CORRELATED SUBQUERY",
                service.correlatedSubquery()
            );

            System.out.println("\nMULTI-TABLE JOIN");

            service.multiTableJoin().forEach(row ->
                System.out.printf(
                    "%-12s %-25s %8.2f%n",
                    row.employee(),
                    row.project(),
                    row.hours()
                )
            );

            System.out.println("\nEXISTS SUBQUERY");

            service.existsSubquery().forEach(
                department -> System.out.println(department.name())
            );

            System.out.println("\nNOT EXISTS SUBQUERY");

            service.notExistsSubquery().forEach(
                department -> System.out.println(department.name())
            );

            printDepartments(
                "CTE DEPARTMENT STATISTICS",
                service.departmentCTE()
            );

            printDepartments(
                "DEPARTMENT VIEW",
                service.departmentView()
            );

            printWindows(service.windowFunctions());

            System.out.println("\nTOP TWO PER DEPARTMENT");
            printWindows(service.topNPerDepartment(2));

            runTests(service);

            System.out.println("\nQUERY AUDIT");
            service.auditLog().forEach(audit ->
                System.out.printf(
                    "%-20s %10d ns%n",
                    audit.queryName(),
                    audit.executionNanos()
                )
            );

        } catch (RuntimeException exception) {
            System.err.println("Enterprise query failure: " +
                exception.getMessage());

            System.exit(1);
        }
    }
}
