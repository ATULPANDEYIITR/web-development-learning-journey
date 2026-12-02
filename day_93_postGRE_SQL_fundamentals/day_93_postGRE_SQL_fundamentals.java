import java.math.BigDecimal;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * PostgreSQL Fundamentals
 *
 * Java 17 standalone relational database model.
 *
 * Concepts:
 * - Database schemas and relational tables
 * - Rows, columns and data types
 * - Primary and foreign keys
 * - Unique and check constraints
 * - One-to-many relationships
 * - Many-to-many relationships
 * - CRUD operations
 * - INNER JOIN
 * - GROUP BY and aggregation
 * - Referential integrity
 * - Transactions and rollback
 */
public class PostgreSQLFundamentals {

    // ========================================================
    // 1. Custom exceptions
    // ========================================================

    static class DatabaseException extends RuntimeException {
        DatabaseException(String message) {
            super(message);
        }
    }

    static class ConstraintViolation extends DatabaseException {
        ConstraintViolation(String message) {
            super(message);
        }
    }

    static class RecordNotFound extends DatabaseException {
        RecordNotFound(String message) {
            super(message);
        }
    }

    // ========================================================
    // 2. Domain records
    // ========================================================

    record Department(
        int id,
        String name
    ) {
        Department {
            if (id <= 0 || name == null || name.isBlank()) {
                throw new ConstraintViolation(
                    "Invalid department."
                );
            }
        }
    }

    record Student(
        int id,
        String name,
        String email,
        int departmentId,
        Instant createdAt
    ) {
        Student {
            if (id <= 0 || departmentId <= 0) {
                throw new ConstraintViolation(
                    "Invalid student identifiers."
                );
            }

            if (name == null || name.isBlank()) {
                throw new ConstraintViolation(
                    "Student name is required."
                );
            }

            if (email == null || !email.matches(
                "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
            )) {
                throw new ConstraintViolation(
                    "Invalid email."
                );
            }

            Objects.requireNonNull(createdAt);
        }
    }

    record Course(
        int id,
        String name,
        int credits
    ) {
        Course {
            if (id <= 0 || name == null || name.isBlank()) {
                throw new ConstraintViolation(
                    "Invalid course."
                );
            }

            if (credits < 1 || credits > 10) {
                throw new ConstraintViolation(
                    "Credits must be between 1 and 10."
                );
            }
        }
    }

    record Enrollment(
        int id,
        int studentId,
        int courseId,
        BigDecimal grade,
        Instant enrolledAt
    ) {
        Enrollment {
            if (id <= 0 || studentId <= 0 || courseId <= 0) {
                throw new ConstraintViolation(
                    "Invalid enrollment identifiers."
                );
            }

            if (grade != null &&
                (grade.compareTo(BigDecimal.ZERO) < 0 ||
                 grade.compareTo(new BigDecimal("100")) > 0)) {
                throw new ConstraintViolation(
                    "Grade must be between 0 and 100."
                );
            }

            Objects.requireNonNull(enrolledAt);
        }
    }

    record EnrollmentKey(
        int studentId,
        int courseId
    ) {}

    record EnrollmentReport(
        String student,
        String course,
        int credits,
        BigDecimal grade
    ) {}

    record DepartmentStatistics(
        String department,
        long studentCount
    ) {}

    // ========================================================
    // 3. Repository interface
    // ========================================================

    interface StudentRepository {
        Student addStudent(
            String name,
            String email,
            int departmentId
        );

        Student findStudent(int studentId);

        void deleteStudent(int studentId);
    }

    // ========================================================
    // 4. Database service
    // ========================================================

    static class UniversityDatabase implements StudentRepository {

        private final Map<Integer, Department> departments =
            new HashMap<>();

        private final Map<Integer, Student> students =
            new HashMap<>();

        private final Map<Integer, Course> courses =
            new HashMap<>();

        private final Map<Integer, Enrollment> enrollments =
            new HashMap<>();

        private final Map<String, Integer> emailIndex =
            new HashMap<>();

        private final Map<EnrollmentKey, Integer> enrollmentIndex =
            new HashMap<>();

        private int departmentSequence = 1;
        private int studentSequence = 1;
        private int courseSequence = 1;
        private int enrollmentSequence = 1;

        // ====================================================
        // INSERT
        // ====================================================

        Department addDepartment(String name) {
            name = requireText(name, "Department name");

            boolean exists = departments.values()
                .stream()
                .anyMatch(d -> d.name().equalsIgnoreCase(name));

            if (exists) {
                throw new ConstraintViolation(
                    "Department already exists."
                );
            }

            Department department = new Department(
                departmentSequence++,
                name
            );

            departments.put(department.id(), department);

            return department;
        }

        @Override
        public Student addStudent(
            String name,
            String email,
            int departmentId
        ) {
            name = requireText(name, "Student name");
            email = validateEmail(email);

            if (!departments.containsKey(departmentId)) {
                throw new ConstraintViolation(
                    "Department foreign key violation."
                );
            }

            if (emailIndex.containsKey(email)) {
                throw new ConstraintViolation(
                    "Email must be unique."
                );
            }

            Student student = new Student(
                studentSequence++,
                name,
                email,
                departmentId,
                Instant.now()
            );

            students.put(student.id(), student);
            emailIndex.put(email, student.id());

            return student;
        }

        Course addCourse(String name, int credits) {
            name = requireText(name, "Course name");

            boolean exists = courses.values()
                .stream()
                .anyMatch(c -> c.name().equalsIgnoreCase(name));

            if (exists) {
                throw new ConstraintViolation(
                    "Course already exists."
                );
            }

            Course course = new Course(
                courseSequence++,
                name,
                credits
            );

            courses.put(course.id(), course);

            return course;
        }

        Enrollment enroll(int studentId, int courseId) {
            if (!students.containsKey(studentId)) {
                throw new ConstraintViolation(
                    "Student foreign key violation."
                );
            }

            if (!courses.containsKey(courseId)) {
                throw new ConstraintViolation(
                    "Course foreign key violation."
                );
            }

            EnrollmentKey key = new EnrollmentKey(
                studentId,
                courseId
            );

            if (enrollmentIndex.containsKey(key)) {
                throw new ConstraintViolation(
                    "Duplicate enrollment."
                );
            }

            Enrollment enrollment = new Enrollment(
                enrollmentSequence++,
                studentId,
                courseId,
                null,
                Instant.now()
            );

            enrollments.put(enrollment.id(), enrollment);
            enrollmentIndex.put(key, enrollment.id());

            return enrollment;
        }

        // ====================================================
        // UPDATE
        // ====================================================

        Enrollment updateGrade(
            int enrollmentId,
            BigDecimal grade
        ) {
            Enrollment old = enrollments.get(enrollmentId);

            if (old == null) {
                throw new RecordNotFound(
                    "Enrollment not found."
                );
            }

            Enrollment updated = new Enrollment(
                old.id(),
                old.studentId(),
                old.courseId(),
                grade,
                old.enrolledAt()
            );

            enrollments.put(enrollmentId, updated);

            return updated;
        }

        // ====================================================
        // SELECT
        // ====================================================

        @Override
        public Student findStudent(int studentId) {
            Student student = students.get(studentId);

            if (student == null) {
                throw new RecordNotFound(
                    "Student not found."
                );
            }

            return student;
        }

        List<Student> findAllStudents() {
            return students.values()
                .stream()
                .sorted((a, b) -> Integer.compare(a.id(), b.id()))
                .toList();
        }

        // ====================================================
        // DELETE
        // ====================================================

        @Override
        public void deleteStudent(int studentId) {
            Student student = findStudent(studentId);

            boolean enrolled = enrollments.values()
                .stream()
                .anyMatch(e -> e.studentId() == studentId);

            if (enrolled) {
                throw new ConstraintViolation(
                    "Student deletion restricted by foreign key."
                );
            }

            students.remove(studentId);
            emailIndex.remove(student.email());
        }

        // ====================================================
        // INNER JOIN
        // ====================================================

        List<Map<String, Object>> studentDepartmentJoin() {
            List<Map<String, Object>> result = new ArrayList<>();

            for (Student student : students.values()) {
                Department department = departments.get(
                    student.departmentId()
                );

                Map<String, Object> row = new HashMap<>();

                row.put("student_id", student.id());
                row.put("student_name", student.name());
                row.put("email", student.email());
                row.put("department_name", department.name());

                result.add(Map.copyOf(row));
            }

            return result;
        }

        // ====================================================
        // MULTI-TABLE JOIN
        // ====================================================

        List<EnrollmentReport> enrollmentJoin() {
            return enrollments.values()
                .stream()
                .map(enrollment -> {
                    Student student = students.get(
                        enrollment.studentId()
                    );

                    Course course = courses.get(
                        enrollment.courseId()
                    );

                    return new EnrollmentReport(
                        student.name(),
                        course.name(),
                        course.credits(),
                        enrollment.grade()
                    );
                })
                .toList();
        }

        // ====================================================
        // GROUP BY and aggregation
        // ====================================================

        List<DepartmentStatistics> departmentStatistics() {
            return departments.values()
                .stream()
                .map(department -> {
                    long count = students.values()
                        .stream()
                        .filter(student ->
                            student.departmentId() == department.id()
                        )
                        .count();

                    return new DepartmentStatistics(
                        department.name(),
                        count
                    );
                })
                .toList();
        }

        // ====================================================
        // Referential integrity
        // ====================================================

        boolean verifyIntegrity() {
            for (Student student : students.values()) {
                if (!departments.containsKey(student.departmentId())) {
                    throw new ConstraintViolation(
                        "Broken student foreign key."
                    );
                }

                if (!Objects.equals(
                    emailIndex.get(student.email()),
                    student.id()
                )) {
                    throw new ConstraintViolation(
                        "Email index inconsistency."
                    );
                }
            }

            Set<EnrollmentKey> verified = new HashSet<>();

            for (Enrollment enrollment : enrollments.values()) {
                if (!students.containsKey(enrollment.studentId()) ||
                    !courses.containsKey(enrollment.courseId())) {
                    throw new ConstraintViolation(
                        "Broken enrollment foreign key."
                    );
                }

                EnrollmentKey key = new EnrollmentKey(
                    enrollment.studentId(),
                    enrollment.courseId()
                );

                if (!verified.add(key)) {
                    throw new ConstraintViolation(
                        "Duplicate enrollment."
                    );
                }
            }

            return true;
        }

        // ====================================================
        // Transaction snapshot
        // ====================================================

        DatabaseSnapshot snapshot() {
            return new DatabaseSnapshot(
                new HashMap<>(departments),
                new HashMap<>(students),
                new HashMap<>(courses),
                new HashMap<>(enrollments),
                new HashMap<>(emailIndex),
                new HashMap<>(enrollmentIndex),
                departmentSequence,
                studentSequence,
                courseSequence,
                enrollmentSequence
            );
        }

        void restore(DatabaseSnapshot snapshot) {
            departments.clear();
            departments.putAll(snapshot.departments());

            students.clear();
            students.putAll(snapshot.students());

            courses.clear();
            courses.putAll(snapshot.courses());

            enrollments.clear();
            enrollments.putAll(snapshot.enrollments());

            emailIndex.clear();
            emailIndex.putAll(snapshot.emailIndex());

            enrollmentIndex.clear();
            enrollmentIndex.putAll(snapshot.enrollmentIndex());

            departmentSequence = snapshot.departmentSequence();
            studentSequence = snapshot.studentSequence();
            courseSequence = snapshot.courseSequence();
            enrollmentSequence = snapshot.enrollmentSequence();
        }

        private static String requireText(
            String value,
            String field
        ) {
            if (value == null || value.isBlank()) {
                throw new ConstraintViolation(
                    field + " cannot be empty."
                );
            }

            return value.trim();
        }

        private static String validateEmail(String email) {
            email = requireText(email, "Email").toLowerCase();

            if (!email.matches("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")) {
                throw new ConstraintViolation(
                    "Invalid email address."
                );
            }

            return email;
        }
    }

    // ========================================================
    // 5. Transaction snapshot record
    // ========================================================

    record DatabaseSnapshot(
        Map<Integer, Department> departments,
        Map<Integer, Student> students,
        Map<Integer, Course> courses,
        Map<Integer, Enrollment> enrollments,
        Map<String, Integer> emailIndex,
        Map<EnrollmentKey, Integer> enrollmentIndex,
        int departmentSequence,
        int studentSequence,
        int courseSequence,
        int enrollmentSequence
    ) {}

    // ========================================================
    // 6. Transaction manager
    // ========================================================

    static class TransactionManager {

        private final UniversityDatabase database;

        TransactionManager(UniversityDatabase database) {
            this.database = database;
        }

        void execute(Runnable operation) {
            DatabaseSnapshot snapshot = database.snapshot();

            try {
                operation.run();
                database.verifyIntegrity();

                System.out.println("Transaction committed.");

            } catch (RuntimeException exception) {
                database.restore(snapshot);

                System.out.println("Transaction rolled back.");

                throw exception;
            }
        }
    }

    // ========================================================
    // 7. Application
    // ========================================================

    public static void main(String[] args) {

        UniversityDatabase database = new UniversityDatabase();

        TransactionManager transactionManager =
            new TransactionManager(database);

        System.out.println("POSTGRESQL FUNDAMENTALS");
        System.out.println("=======================");

        Department cs = database.addDepartment(
            "Computer Science"
        );

        database.addDepartment("Information Technology");

        Student student1 = database.addStudent(
            "Aarav Sharma",
            "aarav@example.com",
            cs.id()
        );

        Student student2 = database.addStudent(
            "Meera Singh",
            "meera@example.com",
            cs.id()
        );

        Course databaseCourse = database.addCourse(
            "Database Systems",
            4
        );

        Course structuresCourse = database.addCourse(
            "Data Structures",
            3
        );

        transactionManager.execute(() -> {
            Enrollment first = database.enroll(
                student1.id(),
                databaseCourse.id()
            );

            database.updateGrade(
                first.id(),
                new BigDecimal("92.50")
            );

            Enrollment second = database.enroll(
                student2.id(),
                databaseCourse.id()
            );

            database.updateGrade(
                second.id(),
                new BigDecimal("87.00")
            );

            database.enroll(
                student1.id(),
                structuresCourse.id()
            );
        });

        System.out.println("\nSTUDENT RECORDS");

        database.findAllStudents().forEach(
            System.out::println
        );

        System.out.println("\nSTUDENT-DEPARTMENT JOIN");

        database.studentDepartmentJoin().forEach(
            System.out::println
        );

        System.out.println("\nENROLLMENT JOIN");

        database.enrollmentJoin().forEach(
            System.out::println
        );

        System.out.println("\nDEPARTMENT AGGREGATION");

        database.departmentStatistics().forEach(
            System.out::println
        );

        System.out.println(
            "\nINTEGRITY: " + database.verifyIntegrity()
        );

        // Duplicate email test.
        try {
            database.addStudent(
                "Duplicate Student",
                "aarav@example.com",
                cs.id()
            );
        } catch (ConstraintViolation exception) {
            System.out.println(
                "Expected constraint error: " +
                exception.getMessage()
            );
        }

        // Invalid foreign key test.
        try {
            database.enroll(999, databaseCourse.id());
        } catch (ConstraintViolation exception) {
            System.out.println(
                "Expected foreign key error: " +
                exception.getMessage()
            );
        }

        // Transaction rollback test.
        try {
            transactionManager.execute(() -> {
                database.addCourse("Temporary Course", 3);

                throw new DatabaseException(
                    "Simulated database failure."
                );
            });
        } catch (DatabaseException exception) {
            System.out.println(
                "Rollback verified: " +
                exception.getMessage()
            );
        }

        System.out.println("\nApplication completed.");
    }
}
