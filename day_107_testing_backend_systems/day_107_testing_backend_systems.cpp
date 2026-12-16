/*
 * Backend System Testing Framework
 *
 * Demonstrates:
 * 1. Unit testing
 * 2. Integration testing
 * 3. API contract simulation
 * 4. Database repository testing
 *
 * Requirements:
 * C++17
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra backend_testing.cpp -o backend_testing
 *
 * Run:
 * ./backend_testing
 */

#include <iostream>
#include <string>
#include <unordered_map>
#include <vector>
#include <functional>
#include <stdexcept>
#include <algorithm>
#include <cctype>
#include <sstream>
#include <iomanip>

using namespace std;

// ============================================================
// TEST FRAMEWORK
// ============================================================

class TestRunner {
private:
    int passed = 0;
    int failed = 0;

public:
    void run(const string& name, function<void()> test) {
        try {
            test();
            passed++;
            cout << "[PASS] " << name << '\n';
        } catch (const exception& error) {
            failed++;
            cerr << "[FAIL] " << name
                 << ": " << error.what() << '\n';
        }
    }

    void expect(bool condition, const string& message) {
        if (!condition) {
            throw runtime_error(message);
        }
    }

    void summary() const {
        cout << "\nTEST RESULTS\n";
        cout << "Passed: " << passed << '\n';
        cout << "Failed: " << failed << '\n';
        cout << "Total: " << passed + failed << '\n';
    }

    int failures() const {
        return failed;
    }
};

// ============================================================
// USER MODEL
// ============================================================

struct User {
    int id;
    string name;
    string email;
};

// ============================================================
// APPLICATION SERVICE
// ============================================================

class UserService {
private:
    unordered_map<int, User> users;
    int nextId = 1;

    static string trim(const string& value) {
        size_t start = value.find_first_not_of(" \t\n\r");

        if (start == string::npos) {
            return "";
        }

        size_t end = value.find_last_not_of(" \t\n\r");

        return value.substr(start, end - start + 1);
    }

    static string normalizeEmail(string email) {
        transform(
            email.begin(),
            email.end(),
            email.begin(),
            [](unsigned char c) {
                return static_cast<char>(tolower(c));
            }
        );

        return email;
    }

    static bool validEmail(const string& email) {
        size_t at = email.find('@');

        if (at == string::npos || at == 0) {
            return false;
        }

        if (email.find('@', at + 1) != string::npos) {
            return false;
        }

        size_t dot = email.find('.', at + 1);

        return dot != string::npos &&
               dot > at + 1 &&
               dot + 1 < email.size();
    }

public:
    User createUser(string name, string email) {
        name = trim(name);
        email = trim(email);

        if (name.empty()) {
            throw invalid_argument("Name cannot be empty");
        }

        if (!validEmail(email)) {
            throw invalid_argument("Invalid email");
        }

        email = normalizeEmail(email);

        for (const auto& entry : users) {
            if (entry.second.email == email) {
                throw invalid_argument("Duplicate email");
            }
        }

        User user{
            nextId++,
            name,
            email
        };

        users.emplace(user.id, user);

        return user;
    }

    bool getUser(int id, User& output) const {
        if (id <= 0) {
            throw invalid_argument("Invalid user ID");
        }

        auto iterator = users.find(id);

        if (iterator == users.end()) {
            return false;
        }

        output = iterator->second;
        return true;
    }

    bool deleteUser(int id) {
        if (id <= 0) {
            throw invalid_argument("Invalid user ID");
        }

        return users.erase(id) > 0;
    }
};

// ============================================================
// DATABASE SIMULATION
// ============================================================

class UserRepository {
private:
    unordered_map<int, User> records;
    unordered_map<string, int> emailIndex;
    int nextId = 1;

public:
    int create(const string& name, const string& email) {
        if (name.empty() || email.empty()) {
            throw invalid_argument("Invalid database record");
        }

        if (emailIndex.count(email)) {
            throw runtime_error("Unique email constraint violation");
        }

        int id = nextId++;

        records.emplace(id, User{id, name, email});
        emailIndex.emplace(email, id);

        return id;
    }

    bool findById(int id, User& output) const {
        auto iterator = records.find(id);

        if (iterator == records.end()) {
            return false;
        }

        output = iterator->second;
        return true;
    }

    size_t count() const {
        return records.size();
    }
};

// ============================================================
// API CONTRACT SIMULATION
// ============================================================

struct APIResponse {
    int status;
    string body;
};

class UserAPI {
private:
    UserService& service;

public:
    explicit UserAPI(UserService& service)
        : service(service) {}

    APIResponse create(const string& name, const string& email) {
        try {
            User user = service.createUser(name, email);

            ostringstream body;

            body << "{"
                 << "\"id\":" << user.id << ","
                 << "\"name\":\"" << user.name << "\","
                 << "\"email\":\"" << user.email << "\""
                 << "}";

            return {201, body.str()};

        } catch (const invalid_argument&) {
            return {400, "{\"error\":\"Invalid input\"}"};

        } catch (const exception&) {
            return {500, "{\"error\":\"Internal error\"}"};
        }
    }

    APIResponse get(int id) {
        try {
            User user;

            if (!service.getUser(id, user)) {
                return {404, "{\"error\":\"User not found\"}"};
            }

            ostringstream body;

            body << "{"
                 << "\"id\":" << user.id << ","
                 << "\"name\":\"" << user.name << "\","
                 << "\"email\":\"" << user.email << "\""
                 << "}";

            return {200, body.str()};

        } catch (const invalid_argument&) {
            return {400, "{\"error\":\"Invalid ID\"}"};
        }
    }
};

// ============================================================
// UNIT TESTS
// ============================================================

void unitTests(TestRunner& runner) {

    runner.run("Create user", [&]() {
        UserService service;

        User user = service.createUser(
            "Atul",
            "atul@example.com"
        );

        runner.expect(user.id == 1, "Incorrect ID");
        runner.expect(user.name == "Atul", "Incorrect name");
    });

    runner.run("Normalize email", [&]() {
        UserService service;

        User user = service.createUser(
            "Atul",
            "ATUL@EXAMPLE.COM"
        );

        runner.expect(
            user.email == "atul@example.com",
            "Email normalization failed"
        );
    });

    runner.run("Reject empty name", [&]() {
        UserService service;

        bool rejected = false;

        try {
            service.createUser("", "a@example.com");
        } catch (const invalid_argument&) {
            rejected = true;
        }

        runner.expect(rejected, "Empty name accepted");
    });

    runner.run("Reject duplicate email", [&]() {
        UserService service;

        service.createUser("A", "a@example.com");

        bool rejected = false;

        try {
            service.createUser("B", "a@example.com");
        } catch (const invalid_argument&) {
            rejected = true;
        }

        runner.expect(rejected, "Duplicate email accepted");
    });

    runner.run("Delete user", [&]() {
        UserService service;

        User user = service.createUser(
            "Delete",
            "delete@example.com"
        );

        runner.expect(
            service.deleteUser(user.id),
            "Delete failed"
        );
    });
}

// ============================================================
// DATABASE TESTS
// ============================================================

void databaseTests(TestRunner& runner) {

    runner.run("Insert database record", [&]() {
        UserRepository repository;

        int id = repository.create(
            "Database",
            "database@example.com"
        );

        User user;

        runner.expect(
            repository.findById(id, user),
            "Record not found"
        );

        runner.expect(
            user.name == "Database",
            "Incorrect database name"
        );
    });

    runner.run("Unique email constraint", [&]() {
        UserRepository repository;

        repository.create("A", "a@example.com");

        bool rejected = false;

        try {
            repository.create("B", "a@example.com");
        } catch (const runtime_error&) {
            rejected = true;
        }

        runner.expect(rejected, "Duplicate accepted");
    });

    runner.run("Database count", [&]() {
        UserRepository repository;

        repository.create("A", "a@example.com");
        repository.create("B", "b@example.com");

        runner.expect(
            repository.count() == 2,
            "Incorrect record count"
        );
    });
}

// ============================================================
// INTEGRATION TESTS
// ============================================================

void integrationTests(TestRunner& runner) {

    runner.run("Create and retrieve workflow", [&]() {
        UserService service;

        User created = service.createUser(
            "Integration",
            "integration@example.com"
        );

        User retrieved;

        runner.expect(
            service.getUser(created.id, retrieved),
            "Retrieval failed"
        );

        runner.expect(
            retrieved.email == created.email,
            "Data mismatch"
        );
    });

    runner.run("Create and delete workflow", [&]() {
        UserService service;

        User user = service.createUser(
            "Temporary",
            "temporary@example.com"
        );

        runner.expect(
            service.deleteUser(user.id),
            "Deletion failed"
        );

        User retrieved;

        runner.expect(
            !service.getUser(user.id, retrieved),
            "Deleted user still exists"
        );
    });
}

// ============================================================
// API TESTS
// ============================================================

void apiTests(TestRunner& runner) {

    runner.run("API creates user", [&]() {
        UserService service;
        UserAPI api(service);

        APIResponse response = api.create(
            "API User",
            "api@example.com"
        );

        runner.expect(
            response.status == 201,
            "Expected HTTP 201"
        );

        runner.expect(
            response.body.find("api@example.com") != string::npos,
            "Email missing from response"
        );
    });

    runner.run("API retrieves user", [&]() {
        UserService service;

        User user = service.createUser(
            "GET User",
            "get@example.com"
        );

        UserAPI api(service);

        APIResponse response = api.get(user.id);

        runner.expect(
            response.status == 200,
            "Expected HTTP 200"
        );
    });

    runner.run("API returns 404", [&]() {
        UserService service;
        UserAPI api(service);

        APIResponse response = api.get(999);

        runner.expect(
            response.status == 404,
            "Expected HTTP 404"
        );
    });

    runner.run("API rejects invalid input", [&]() {
        UserService service;
        UserAPI api(service);

        APIResponse response = api.create(
            "",
            "invalid"
        );

        runner.expect(
            response.status == 400,
            "Expected HTTP 400"
        );
    });
}

// ============================================================
// MAIN
// ============================================================

int main() {
    TestRunner runner;

    cout << "\nUNIT TESTS\n";
    unitTests(runner);

    cout << "\nDATABASE TESTS\n";
    databaseTests(runner);

    cout << "\nINTEGRATION TESTS\n";
    integrationTests(runner);

    cout << "\nAPI TESTS\n";
    apiTests(runner);

    runner.summary();

    return runner.failures() == 0 ? 0 : 1;
}
