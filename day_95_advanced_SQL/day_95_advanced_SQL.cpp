#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

/*
 * Advanced SQL relational analytics engine.
 *
 * C++17 implementation of:
 * - Relational joins
 * - Subquery-style filtering
 * - CTE-style intermediate relations
 * - Window functions
 * - Ranking and running aggregates
 * - View-like reusable projections
 * - Merge-free, immutable analytical processing
 */

using namespace std;

struct Department {
    int id;
    string name;
    string location;
};

struct Employee {
    int id;
    string name;
    int departmentId;
    int managerId;
    double salary;
};

struct Project {
    int id;
    string name;
    int departmentId;
    double budget;
};

struct Assignment {
    int employeeId;
    int projectId;
    double hours;
};

struct EmployeeDepartment {
    string employee;
    string department;
    double salary;
};

struct DepartmentStatistics {
    int departmentId;
    string department;
    int employeeCount;
    double averageSalary;
    double totalSalary;
};

struct WindowRecord {
    string employee;
    int departmentId;
    double salary;
    int rowNumber;
    int rank;
    int denseRank;
    double runningSalary;
};

enum class JoinType {
    INNER,
    LEFT
};

class Repository {
private:
    vector<Department> departments;
    vector<Employee> employees;
    vector<Project> projects;
    vector<Assignment> assignments;

public:
    Repository() {
        departments = {
            {1, "Engineering", "Bangalore"},
            {2, "Data Science", "Hyderabad"},
            {3, "Finance", "Mumbai"},
            {4, "Cybersecurity", "Delhi"},
            {5, "Research", "Pune"}
        };

        employees = {
            {101, "Ananya", 1, 0, 150000},
            {102, "Rahul", 1, 101, 110000},
            {103, "Priya", 2, 0, 145000},
            {104, "Arjun", 2, 103, 95000},
            {105, "Neha", 3, 0, 125000},
            {106, "Vikram", 4, 0, 160000},
            {107, "Meera", 1, 101, 110000},
            {108, "Karan", 0, 0, 80000}
        };

        projects = {
            {201, "Cloud Platform", 1, 500000},
            {202, "Predictive Analytics", 2, 350000},
            {203, "Financial Audit", 3, 200000},
            {204, "Threat Detection", 4, 450000},
            {205, "Quantum Research", 5, 600000}
        };

        assignments = {
            {101, 201, 320},
            {102, 201, 250},
            {107, 201, 180},
            {103, 202, 400},
            {104, 202, 210},
            {105, 203, 160},
            {106, 204, 350}
        };

        validate();
    }

    const vector<Employee>& getEmployees() const {
        return employees;
    }

    const vector<Department>& getDepartments() const {
        return departments;
    }

    const vector<Project>& getProjects() const {
        return projects;
    }

    const vector<Assignment>& getAssignments() const {
        return assignments;
    }

    void validate() const {
        unordered_set<int> employeeIds;
        unordered_set<int> departmentIds;
        unordered_set<int> projectIds;

        for (const auto& department : departments) {
            if (department.id <= 0 ||
                !departmentIds.insert(department.id).second) {
                throw runtime_error("Invalid or duplicate department.");
            }
        }

        for (const auto& employee : employees) {
            if (employee.id <= 0 ||
                !employeeIds.insert(employee.id).second ||
                employee.salary <= 0 ||
                !isfinite(employee.salary)) {
                throw runtime_error("Invalid employee record.");
            }

            if (employee.departmentId != 0 &&
                !departmentIds.count(employee.departmentId)) {
                throw runtime_error("Unknown employee department.");
            }

            if (employee.managerId != 0 &&
                !employeeIds.count(employee.managerId)) {
                // Validate managers in a second pass.
            }
        }

        for (const auto& employee : employees) {
            if (employee.managerId != 0 &&
                !employeeIds.count(employee.managerId)) {
                throw runtime_error("Unknown employee manager.");
            }
        }

        for (const auto& project : projects) {
            if (project.id <= 0 ||
                !projectIds.insert(project.id).second ||
                project.budget < 0 ||
                !departmentIds.count(project.departmentId)) {
                throw runtime_error("Invalid project.");
            }
        }

        set<pair<int, int>> assignmentKeys;

        for (const auto& assignment : assignments) {
            if (!employeeIds.count(assignment.employeeId) ||
                !projectIds.count(assignment.projectId) ||
                assignment.hours < 0 ||
                !assignmentKeys.insert({
                    assignment.employeeId,
                    assignment.projectId
                }).second) {
                throw runtime_error("Invalid project assignment.");
            }
        }
    }

    vector<EmployeeDepartment> innerJoin() const {
        unordered_map<int, const Department*> index;

        for (const auto& department : departments) {
            index[department.id] = &department;
        }

        vector<EmployeeDepartment> result;

        for (const auto& employee : employees) {
            auto it = index.find(employee.departmentId);

            if (it != index.end()) {
                result.push_back({
                    employee.name,
                    it->second->name,
                    employee.salary
                });
            }
        }

        return result;
    }

    vector<EmployeeDepartment> leftJoin() const {
        unordered_map<int, const Department*> index;

        for (const auto& department : departments) {
            index[department.id] = &department;
        }

        vector<EmployeeDepartment> result;

        for (const auto& employee : employees) {
            auto it = index.find(employee.departmentId);

            result.push_back({
                employee.name,
                it == index.end() ? "Unassigned" : it->second->name,
                employee.salary
            });
        }

        return result;
    }

    vector<pair<string, string>> selfJoin() const {
        unordered_map<int, string> employeeIndex;

        for (const auto& employee : employees) {
            employeeIndex[employee.id] = employee.name;
        }

        vector<pair<string, string>> result;

        for (const auto& employee : employees) {
            string manager = "No Manager";

            auto it = employeeIndex.find(employee.managerId);

            if (it != employeeIndex.end()) {
                manager = it->second;
            }

            result.push_back({employee.name, manager});
        }

        return result;
    }

    vector<tuple<string, string, double>> multiTableJoin() const {
        unordered_map<int, const Employee*> employeeIndex;
        unordered_map<int, const Project*> projectIndex;

        for (const auto& employee : employees) {
            employeeIndex[employee.id] = &employee;
        }

        for (const auto& project : projects) {
            projectIndex[project.id] = &project;
        }

        vector<tuple<string, string, double>> result;

        for (const auto& assignment : assignments) {
            const auto& employee =
                employeeIndex.at(assignment.employeeId);

            const auto& project =
                projectIndex.at(assignment.projectId);

            result.emplace_back(
                employee->name,
                project->name,
                assignment.hours
            );
        }

        return result;
    }

    double organizationAverage() const {
        if (employees.empty()) {
            throw runtime_error("Cannot calculate average of empty relation.");
        }

        double total = accumulate(
            employees.begin(),
            employees.end(),
            0.0,
            [](double sum, const Employee& employee) {
                return sum + employee.salary;
            }
        );

        return total / employees.size();
    }

    vector<Employee> scalarSubquery() const {
        const double average = organizationAverage();

        vector<Employee> result;

        copy_if(
            employees.begin(),
            employees.end(),
            back_inserter(result),
            [average](const Employee& employee) {
                return employee.salary > average;
            }
        );

        return result;
    }

    vector<Employee> correlatedSubquery() const {
        unordered_map<int, pair<double, int>> aggregates;

        for (const auto& employee : employees) {
            if (employee.departmentId == 0) {
                continue;
            }

            auto& aggregate = aggregates[employee.departmentId];

            aggregate.first += employee.salary;
            aggregate.second++;
        }

        vector<Employee> result;

        for (const auto& employee : employees) {
            if (employee.departmentId == 0) {
                continue;
            }

            const auto& aggregate = aggregates.at(
                employee.departmentId
            );

            double average =
                aggregate.first / aggregate.second;

            if (employee.salary > average) {
                result.push_back(employee);
            }
        }

        return result;
    }

    vector<DepartmentStatistics> cteDepartmentStatistics() const {
        // First stage: materialize department aggregates.
        unordered_map<int, pair<double, int>> aggregate;

        for (const auto& employee : employees) {
            if (employee.departmentId == 0) {
                continue;
            }

            auto& current = aggregate[employee.departmentId];

            current.first += employee.salary;
            current.second++;
        }

        // Second stage: join the intermediate relation with departments.
        vector<DepartmentStatistics> result;

        for (const auto& department : departments) {
            auto it = aggregate.find(department.id);

            if (it == aggregate.end()) {
                continue;
            }

            double average =
                it->second.first / it->second.second;

            if (average > 100000) {
                result.push_back({
                    department.id,
                    department.name,
                    it->second.second,
                    average,
                    it->second.first
                });
            }
        }

        return result;
    }

    vector<WindowRecord> windowFunctions() const {
        unordered_map<int, vector<Employee>> partitions;

        for (const auto& employee : employees) {
            partitions[employee.departmentId].push_back(employee);
        }

        vector<WindowRecord> result;

        for (auto& [departmentId, group] : partitions) {
            sort(
                group.begin(),
                group.end(),
                [](const Employee& a, const Employee& b) {
                    if (a.salary != b.salary) {
                        return a.salary > b.salary;
                    }

                    return a.id < b.id;
                }
            );

            int rowNumber = 0;
            int rank = 0;
            int denseRank = 0;
            double runningSalary = 0;
            optional<double> previousSalary;

            for (const auto& employee : group) {
                rowNumber++;

                if (!previousSalary ||
                    *previousSalary != employee.salary) {
                    rank = rowNumber;
                    denseRank++;
                    previousSalary = employee.salary;
                }

                runningSalary += employee.salary;

                result.push_back({
                    employee.name,
                    departmentId,
                    employee.salary,
                    rowNumber,
                    rank,
                    denseRank,
                    runningSalary
                });
            }
        }

        sort(
            result.begin(),
            result.end(),
            [](const WindowRecord& a, const WindowRecord& b) {
                if (a.departmentId != b.departmentId) {
                    return a.departmentId < b.departmentId;
                }

                return a.rowNumber < b.rowNumber;
            }
        );

        return result;
    }

    vector<Employee> topNPerDepartment(int limit) const {
        if (limit < 1 || limit > 100) {
            throw invalid_argument("Ranking limit must be between 1 and 100.");
        }

        auto windows = windowFunctions();

        unordered_map<int, unordered_map<string, int>> positions;

        for (const auto& row : windows) {
            positions[row.departmentId][row.employee] = row.rowNumber;
        }

        vector<Employee> result;

        for (const auto& employee : employees) {
            if (employee.departmentId == 0) {
                continue;
            }

            if (positions[employee.departmentId][employee.name] <= limit) {
                result.push_back(employee);
            }
        }

        sort(
            result.begin(),
            result.end(),
            [](const Employee& a, const Employee& b) {
                if (a.departmentId != b.departmentId) {
                    return a.departmentId < b.departmentId;
                }

                return a.salary > b.salary;
            }
        );

        return result;
    }

    vector<DepartmentStatistics> departmentView() const {
        unordered_map<int, pair<double, int>> aggregates;

        for (const auto& employee : employees) {
            if (employee.departmentId == 0) {
                continue;
            }

            auto& current = aggregates[employee.departmentId];
            current.first += employee.salary;
            current.second++;
        }

        vector<DepartmentStatistics> result;

        for (const auto& department : departments) {
            auto it = aggregates.find(department.id);

            if (it == aggregates.end()) {
                result.push_back({
                    department.id,
                    department.name,
                    0,
                    0,
                    0
                });
                continue;
            }

            result.push_back({
                department.id,
                department.name,
                it->second.second,
                it->second.first / it->second.second,
                it->second.first
            });
        }

        return result;
    }
};

void printEmployees(
    const string& title,
    const vector<Employee>& rows
) {
    cout << "\n" << title << "\n";
    cout << string(65, '-') << "\n";

    for (const auto& employee : rows) {
        cout << left
             << setw(12) << employee.name
             << setw(12) << employee.departmentId
             << fixed << setprecision(2)
             << employee.salary << "\n";
    }
}

void printStatistics(
    const vector<DepartmentStatistics>& rows
) {
    cout << "\nDEPARTMENT STATISTICS\n";
    cout << string(75, '-') << "\n";

    for (const auto& row : rows) {
        cout << left
             << setw(18) << row.department
             << setw(12) << row.employeeCount
             << setw(15) << fixed << setprecision(2)
             << row.averageSalary
             << row.totalSalary << "\n";
    }
}

void printWindows(const vector<WindowRecord>& rows) {
    cout << "\nWINDOW FUNCTION RESULTS\n";
    cout << string(85, '-') << "\n";

    for (const auto& row : rows) {
        cout << left
             << setw(12) << row.employee
             << setw(12) << row.departmentId
             << setw(12) << row.salary
             << setw(8) << row.rowNumber
             << setw(8) << row.rank
             << setw(8) << row.denseRank
             << row.runningSalary << "\n";
    }
}

void runTests(const Repository& repository) {
    if (repository.innerJoin().size() != 7) {
        throw runtime_error("INNER JOIN test failed.");
    }

    if (repository.leftJoin().size() != 8) {
        throw runtime_error("LEFT JOIN test failed.");
    }

    if (repository.scalarSubquery().empty()) {
        throw runtime_error("Scalar subquery test failed.");
    }

    if (repository.windowFunctions().size() != 8) {
        throw runtime_error("Window function test failed.");
    }

    if (repository.departmentView().size() != 5) {
        throw runtime_error("View test failed.");
    }

    try {
        repository.topNPerDepartment(0);
        throw runtime_error("Invalid ranking limit was accepted.");
    } catch (const invalid_argument&) {
        cout << "\nInvalid input correctly rejected.\n";
    }

    cout << "All C++17 validation tests passed.\n";
}

int main() {
    try {
        Repository repository;

        cout << fixed << setprecision(2);

        cout << "ADVANCED SQL RELATIONAL ANALYTICS ENGINE\n";

        printEmployees("INNER JOIN", [&]() {
            vector<Employee> result;

            for (const auto& row : repository.innerJoin()) {
                result.push_back({
                    0, row.employee, 0, 0, row.salary
                });
            }

            return result;
        }());

        printEmployees(
            "SCALAR SUBQUERY: ABOVE ORGANIZATION AVERAGE",
            repository.scalarSubquery()
        );

        printEmployees(
            "CORRELATED SUBQUERY: ABOVE DEPARTMENT AVERAGE",
            repository.correlatedSubquery()
        );

        printStatistics(
            repository.cteDepartmentStatistics()
        );

        printStatistics(
            repository.departmentView()
        );

        printWindows(repository.windowFunctions());

        printEmployees(
            "TOP TWO EMPLOYEES PER DEPARTMENT",
            repository.topNPerDepartment(2)
        );

        cout << "\nMULTI-TABLE JOIN\n";

        for (const auto& [employee, project, hours] :
             repository.multiTableJoin()) {
            cout << left
                 << setw(12) << employee
                 << setw(25) << project
                 << hours << " hours\n";
        }

        cout << "\nSELF JOIN: EMPLOYEE AND MANAGER\n";

        for (const auto& [employee, manager] :
             repository.selfJoin()) {
            cout << employee << " -> " << manager << "\n";
        }

        runTests(repository);

        cout << "\nOrganization average salary: "
             << repository.organizationAverage() << "\n";

        cout << "Execution completed successfully.\n";

        return 0;

    } catch (const exception& error) {
        cerr << "Execution error: " << error.what() << "\n";
        return 1;
    }
}
