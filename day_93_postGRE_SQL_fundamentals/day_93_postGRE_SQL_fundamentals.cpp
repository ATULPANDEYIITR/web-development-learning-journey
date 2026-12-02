#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <tuple>
#include <vector>

using namespace std;

// ============================================================
// 1. Domain models
// ============================================================

struct Department {
    int id;
    string name;
};

struct Student {
    int id;
    string name;
    string email;
    int departmentId;
};

struct Course {
    int id;
    string name;
    int credits;
};

struct Enrollment {
    int id;
    int studentId;
    int courseId;
    double grade;
    bool graded;
};

class ConstraintViolation : public runtime_error {
public:
    explicit ConstraintViolation(const string& message)
        : runtime_error(message) {}
};

class RecordNotFound : public runtime_error {
public:
    explicit RecordNotFound(const string& message)
        : runtime_error(message) {}
};

// ============================================================
// 2. Relational database engine
// ============================================================

class UniversityDatabase {
private:
    map<int, Department> departments;
    map<int, Student> students;
    map<int, Course> courses;
    map<int, Enrollment> enrollments;

    map<string, int> emailIndex;
    set<pair<int, int>> enrollmentIndex;

    int nextDepartmentId = 1;
    int nextStudentId = 1;
    int nextCourseId = 1;
    int nextEnrollmentId = 1;

    static string normalizeEmail(const string& email) {
        string result = email;

        transform(
            result.begin(),
            result.end(),
            result.begin(),
            [](unsigned char c) {
                return static_cast<char>(tolower(c));
            }
        );

        return result;
    }

    static void validateText(const string& value,
                             const string& field) {
        if (value.empty() ||
            value.find_first_not_of(" \t\n\r") == string::npos) {
            throw ConstraintViolation(field + " cannot be empty.");
        }
    }

public:

    // ========================================================
    // 3. INSERT operations
    // ========================================================

    int addDepartment(const string& name) {
        validateText(name, "Department name");

        for (const auto& [id, department] : departments) {
            if (department.name == name) {
                throw ConstraintViolation("Duplicate department.");
            }
        }

        int id = nextDepartmentId++;

        departments.emplace(
            id,
            Department{id, name}
        );

        return id;
    }

    int addStudent(
        const string& name,
        const string& email,
        int departmentId
    ) {
        validateText(name, "Student name");
        validateText(email, "Email");

        string normalized = normalizeEmail(email);

        if (normalized.find('@') == string::npos ||
            normalized.find('.', normalized.find('@')) == string::npos) {
            throw ConstraintViolation("Invalid email.");
        }

        if (!departments.count(departmentId)) {
            throw ConstraintViolation(
                "Department foreign key violation."
            );
        }

        if (emailIndex.count(normalized)) {
            throw ConstraintViolation("Email must be unique.");
        }

        int id = nextStudentId++;

        Student student{
            id,
            name,
            normalized,
            departmentId
        };

        students.emplace(id, student);
        emailIndex.emplace(normalized, id);

        return id;
    }

    int addCourse(const string& name, int credits) {
        validateText(name, "Course name");

        if (credits < 1 || credits > 10) {
            throw ConstraintViolation(
                "Credits must be between 1 and 10."
            );
        }

        for (const auto& [id, course] : courses) {
            if (course.name == name) {
                throw ConstraintViolation("Duplicate course.");
            }
        }

        int id = nextCourseId++;

        courses.emplace(
            id,
            Course{id, name, credits}
        );

        return id;
    }

    int enroll(int studentId, int courseId) {
        if (!students.count(studentId)) {
            throw ConstraintViolation("Student does not exist.");
        }

        if (!courses.count(courseId)) {
            throw ConstraintViolation("Course does not exist.");
        }

        pair<int, int> key{studentId, courseId};

        if (enrollmentIndex.count(key)) {
            throw ConstraintViolation("Duplicate enrollment.");
        }

        int id = nextEnrollmentId++;

        enrollments.emplace(
            id,
            Enrollment{id, studentId, courseId, 0.0, false}
        );

        enrollmentIndex.insert(key);

        return id;
    }

    // ========================================================
    // 4. UPDATE operations
    // ========================================================

    void updateGrade(int enrollmentId, double grade) {
        if (!isfinite(grade) || grade < 0 || grade > 100) {
            throw ConstraintViolation(
                "Grade must be between 0 and 100."
            );
        }

        auto iterator = enrollments.find(enrollmentId);

        if (iterator == enrollments.end()) {
            throw RecordNotFound("Enrollment not found.");
        }

        iterator->second.grade = grade;
        iterator->second.graded = true;
    }

    // ========================================================
    // 5. DELETE operations
    // ========================================================

    void deleteStudent(int studentId) {
        auto iterator = students.find(studentId);

        if (iterator == students.end()) {
            throw RecordNotFound("Student not found.");
        }

        for (const auto& [id, enrollment] : enrollments) {
            if (enrollment.studentId == studentId) {
                throw ConstraintViolation(
                    "Deletion blocked by foreign key."
                );
            }
        }

        emailIndex.erase(iterator->second.email);
        students.erase(iterator);
    }

    // ========================================================
    // 6. INNER JOIN
    // ========================================================

    void printStudentDepartmentJoin() const {
        cout << "\nSTUDENT-DEPARTMENT INNER JOIN\n";

        cout << left
             << setw(8) << "ID"
             << setw(22) << "STUDENT"
             << setw(25) << "DEPARTMENT"
             << '\n';

        for (const auto& [id, student] : students) {
            auto department = departments.find(
                student.departmentId
            );

            if (department != departments.end()) {
                cout << left
                     << setw(8) << student.id
                     << setw(22) << student.name
                     << setw(25) << department->second.name
                     << '\n';
            }
        }
    }

    // ========================================================
    // 7. MULTI-TABLE JOIN
    // ========================================================

    void printEnrollmentJoin() const {
        cout << "\nENROLLMENT JOIN\n";

        for (const auto& [id, enrollment] : enrollments) {
            const Student& student =
                students.at(enrollment.studentId);

            const Course& course =
                courses.at(enrollment.courseId);

            cout << "Enrollment: " << id
                 << " | Student: " << student.name
                 << " | Course: " << course.name
                 << " | Credits: " << course.credits
                 << " | Grade: ";

            if (enrollment.graded) {
                cout << fixed << setprecision(2)
                     << enrollment.grade;
            } else {
                cout << "Not graded";
            }

            cout << '\n';
        }
    }

    // ========================================================
    // 8. GROUP BY and aggregation
    // ========================================================

    void printDepartmentStatistics() const {
        map<int, int> counts;

        for (const auto& [id, department] : departments) {
            counts[department.id] = 0;
        }

        for (const auto& [id, student] : students) {
            counts[student.departmentId]++;
        }

        cout << "\nDEPARTMENT STATISTICS\n";

        for (const auto& [id, count] : counts) {
            cout << departments.at(id).name
                 << " | Students: " << count << '\n';
        }
    }

    // ========================================================
    // 9. Referential integrity
    // ========================================================

    bool verifyIntegrity() const {
        for (const auto& [id, student] : students) {
            if (!departments.count(student.departmentId)) {
                throw ConstraintViolation(
                    "Broken student foreign key."
                );
            }

            auto index = emailIndex.find(student.email);

            if (index == emailIndex.end() ||
                index->second != student.id) {
                throw ConstraintViolation(
                    "Email index inconsistency."
                );
            }
        }

        set<pair<int, int>> verifiedPairs;

        for (const auto& [id, enrollment] : enrollments) {
            if (!students.count(enrollment.studentId) ||
                !courses.count(enrollment.courseId)) {
                throw ConstraintViolation(
                    "Broken enrollment foreign key."
                );
            }

            auto key = make_pair(
                enrollment.studentId,
                enrollment.courseId
            );

            if (!verifiedPairs.insert(key).second) {
                throw ConstraintViolation(
                    "Duplicate enrollment."
                );
            }
        }

        return true;
    }

    // ========================================================
    // 10. Transaction simulation
    // ========================================================

    template <typename Operation>
    void transaction(Operation operation) {
        // Copy-on-write is represented by a complete state
        // snapshot. Production databases use WAL and MVCC.
        auto departmentsBackup = departments;
        auto studentsBackup = students;
        auto coursesBackup = courses;
        auto enrollmentsBackup = enrollments;
        auto emailBackup = emailIndex;
        auto enrollmentBackup = enrollmentIndex;

        int departmentSequence = nextDepartmentId;
        int studentSequence = nextStudentId;
        int courseSequence = nextCourseId;
        int enrollmentSequence = nextEnrollmentId;

        try {
            operation(*this);
            verifyIntegrity();

            cout << "Transaction committed.\n";

        } catch (...) {
            departments = move(departmentsBackup);
            students = move(studentsBackup);
            courses = move(coursesBackup);
            enrollments = move(enrollmentsBackup);
            emailIndex = move(emailBackup);
            enrollmentIndex = move(enrollmentBackup);

            nextDepartmentId = departmentSequence;
            nextStudentId = studentSequence;
            nextCourseId = courseSequence;
            nextEnrollmentId = enrollmentSequence;

            cout << "Transaction rolled back.\n";

            throw;
        }
    }
};

// ============================================================
// 11. Application
// ============================================================

int main() {
    try {
        UniversityDatabase database;

        cout << "POSTGRESQL FUNDAMENTALS\n";
        cout << "=======================\n";

        int cs = database.addDepartment("Computer Science");

        database.addDepartment("Information Technology");

        int student1 = database.addStudent(
            "Aarav Sharma",
            "aarav@example.com",
            cs
        );

        int student2 = database.addStudent(
            "Meera Singh",
            "meera@example.com",
            cs
        );

        int databaseCourse = database.addCourse(
            "Database Systems",
            4
        );

        int structuresCourse = database.addCourse(
            "Data Structures",
            3
        );

        database.transaction([&](UniversityDatabase& db) {
            int first = db.enroll(student1, databaseCourse);
            db.updateGrade(first, 92.5);

            int second = db.enroll(student2, databaseCourse);
            db.updateGrade(second, 87.0);

            db.enroll(student1, structuresCourse);
        });

        database.printStudentDepartmentJoin();
        database.printEnrollmentJoin();
        database.printDepartmentStatistics();

        cout << "\nINTEGRITY CHECK: "
             << boolalpha
             << database.verifyIntegrity()
             << '\n';

        // Duplicate email test.
        try {
            database.addStudent(
                "Duplicate Student",
                "aarav@example.com",
                cs
            );
        } catch (const ConstraintViolation& error) {
            cout << "\nExpected error: "
                 << error.what() << '\n';
        }

        // Invalid foreign key test.
        try {
            database.enroll(999, databaseCourse);
        } catch (const ConstraintViolation& error) {
            cout << "Expected error: "
                 << error.what() << '\n';
        }

        // Rollback test.
        try {
            database.transaction([](UniversityDatabase& db) {
                db.addCourse("Temporary Course", 3);
                throw runtime_error("Simulated failure.");
            });
        } catch (const exception& error) {
            cout << "Rollback verified: "
                 << error.what() << '\n';
        }

        cout << "\nExecution completed successfully.\n";

    } catch (const exception& error) {
        cerr << "Application failure: "
             << error.what() << '\n';

        return 1;
    }

    return 0;
}
