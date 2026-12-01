#include <algorithm>
#include <cmath>
#include <cctype>
#include <iostream>
#include <map>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <variant>
#include <vector>

/*
 * API Validation and Governance Engine
 * C++17, standard library only.
 *
 * Models:
 * - Request structure
 * - Schema validation
 * - Type checking
 * - Sanitization
 * - Cross-field constraints
 * - Structured errors
 * - Merge-like policy evaluation for request acceptance
 */

// ============================================================
// 1. DOMAIN TYPES
// ============================================================

enum class ErrorCode {
    REQUIRED,
    INVALID_TYPE,
    INVALID_FORMAT,
    OUT_OF_RANGE,
    UNKNOWN_FIELD,
    INVALID_ENUM,
    DUPLICATE_VALUE,
    VALIDATION_FAILED
};

std::string errorCodeName(ErrorCode code) {
    switch (code) {
        case ErrorCode::REQUIRED: return "REQUIRED";
        case ErrorCode::INVALID_TYPE: return "INVALID_TYPE";
        case ErrorCode::INVALID_FORMAT: return "INVALID_FORMAT";
        case ErrorCode::OUT_OF_RANGE: return "OUT_OF_RANGE";
        case ErrorCode::UNKNOWN_FIELD: return "UNKNOWN_FIELD";
        case ErrorCode::INVALID_ENUM: return "INVALID_ENUM";
        case ErrorCode::DUPLICATE_VALUE: return "DUPLICATE_VALUE";
        case ErrorCode::VALIDATION_FAILED: return "VALIDATION_FAILED";
    }

    return "UNKNOWN";
}

using Value = std::variant<
    std::nullptr_t,
    bool,
    double,
    std::string
>;

using Request = std::map<std::string, Value>;

struct ValidationIssue {
    std::string field;
    ErrorCode code;
    std::string message;
};

struct ValidationResult {
    bool valid = false;
    Request data;
    std::vector<ValidationIssue> errors;
};

// ============================================================
// 2. FIELD SCHEMA
// ============================================================

struct FieldSchema {
    std::string name;
    std::string type;

    bool required = true;
    bool nullable = false;

    double minimum = -INFINITY;
    double maximum = INFINITY;

    std::size_t minLength = 0;
    std::size_t maxLength = 100000;

    std::string pattern;
    std::set<std::string> allowedValues;
};

struct RequestSchema {
    std::string name;
    std::map<std::string, FieldSchema> fields;
    bool rejectUnknown = true;
};

// ============================================================
// 3. SANITIZATION
// ============================================================

class Sanitizer {
public:

    static std::string trim(const std::string& input) {
        std::size_t start = 0;
        std::size_t end = input.size();

        while (start < end &&
               std::isspace(static_cast<unsigned char>(input[start]))) {
            ++start;
        }

        while (end > start &&
               std::isspace(static_cast<unsigned char>(input[end - 1]))) {
            --end;
        }

        return input.substr(start, end - start);
    }

    static std::string lowercase(std::string value) {
        std::transform(
            value.begin(),
            value.end(),
            value.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::tolower(c));
            }
        );

        return value;
    }

    static std::string username(const std::string& input) {
        std::string value = lowercase(trim(input));

        if (value.size() < 3 || value.size() > 30) {
            throw std::invalid_argument("Username length is invalid.");
        }

        if (!std::regex_match(value, std::regex("[a-z0-9_]+"))) {
            throw std::invalid_argument("Username contains invalid characters.");
        }

        return value;
    }

    static std::string email(const std::string& input) {
        std::string value = lowercase(trim(input));

        if (value.size() > 254 ||
            !std::regex_match(
                value,
                std::regex(
                    "[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+"
                    "@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+"
                )
            )) {
            throw std::invalid_argument("Invalid email address.");
        }

        return value;
    }

    static std::string plainText(const std::string& input) {
        std::string value = trim(input);

        if (std::regex_search(value, std::regex("<[^>]*>"))) {
            throw std::invalid_argument("HTML markup is not permitted.");
        }

        return value;
    }

    static std::string httpsURL(const std::string& input) {
        std::string value = trim(input);

        if (value.rfind("https://", 0) != 0) {
            throw std::invalid_argument("Only HTTPS URLs are permitted.");
        }

        if (value.find('@') != std::string::npos) {
            throw std::invalid_argument("URL credentials are not permitted.");
        }

        if (value.size() > 2048) {
            throw std::invalid_argument("URL exceeds maximum length.");
        }

        return value;
    }
};

// ============================================================
// 4. SCHEMA VALIDATION ENGINE
// ============================================================

class ValidationEngine {

private:

    static std::string actualType(const Value& value) {
        if (std::holds_alternative<std::nullptr_t>(value)) {
            return "null";
        }

        if (std::holds_alternative<bool>(value)) {
            return "boolean";
        }

        if (std::holds_alternative<double>(value)) {
            return "number";
        }

        return "string";
    }

    static void addError(
        std::vector<ValidationIssue>& errors,
        const std::string& field,
        ErrorCode code,
        const std::string& message
    ) {
        errors.push_back({field, code, message});
    }

public:

    ValidationResult validate(
        const Request& request,
        const RequestSchema& schema
    ) const {

        ValidationResult result;

        // Unknown fields are rejected to prevent mass assignment.
        if (schema.rejectUnknown) {
            for (const auto& [name, value] : request) {
                if (schema.fields.find(name) == schema.fields.end()) {
                    addError(
                        result.errors,
                        name,
                        ErrorCode::UNKNOWN_FIELD,
                        "Field is not declared in the schema."
                    );
                }
            }
        }

        for (const auto& [name, field] : schema.fields) {

            auto it = request.find(name);

            if (it == request.end()) {
                if (field.required) {
                    addError(
                        result.errors,
                        name,
                        ErrorCode::REQUIRED,
                        "Required field is missing."
                    );
                }

                continue;
            }

            const Value& original = it->second;

            if (std::holds_alternative<std::nullptr_t>(original)) {
                if (field.nullable) {
                    result.data[name] = original;
                } else {
                    addError(
                        result.errors,
                        name,
                        ErrorCode::INVALID_TYPE,
                        "Null is not permitted."
                    );
                }

                continue;
            }

            std::string type = actualType(original);

            if (type != field.type) {
                addError(
                    result.errors,
                    name,
                    ErrorCode::INVALID_TYPE,
                    "Expected " + field.type + "."
                );

                continue;
            }

            try {
                Value normalized = original;

                if (type == "string") {

                    std::string value = std::get<std::string>(original);

                    if (field.maxLength < value.size() ||
                        field.minLength > value.size()) {
                        throw std::out_of_range("String length is invalid.");
                    }

                    if (!field.pattern.empty() &&
                        !std::regex_match(value, std::regex(field.pattern))) {
                        throw std::invalid_argument("Invalid string format.");
                    }

                    if (name == "username") {
                        value = Sanitizer::username(value);
                    } else if (name == "email") {
                        value = Sanitizer::email(value);
                    } else if (name == "website") {
                        value = Sanitizer::httpsURL(value);
                    } else if (name == "bio") {
                        value = Sanitizer::plainText(value);
                    }

                    if (!field.allowedValues.empty() &&
                        field.allowedValues.find(value) == field.allowedValues.end()) {
                        addError(
                            result.errors,
                            name,
                            ErrorCode::INVALID_ENUM,
                            "Value is not permitted."
                        );

                        continue;
                    }

                    normalized = value;
                }

                if (type == "number") {
                    double value = std::get<double>(original);

                    if (!std::isfinite(value) ||
                        value < field.minimum ||
                        value > field.maximum) {
                        throw std::out_of_range("Numeric value is outside permitted limits.");
                    }
                }

                result.data[name] = normalized;

            } catch (const std::out_of_range& error) {
                addError(
                    result.errors,
                    name,
                    ErrorCode::OUT_OF_RANGE,
                    error.what()
                );

            } catch (const std::exception& error) {
                addError(
                    result.errors,
                    name,
                    ErrorCode::INVALID_FORMAT,
                    error.what()
                );
            }
        }

        result.valid = result.errors.empty();

        if (!result.valid) {
            result.data.clear();
        }

        return result;
    }
};

// ============================================================
// 5. USER SCHEMA
// ============================================================

RequestSchema createUserSchema() {

    RequestSchema schema;
    schema.name = "CreateUser";

    schema.fields.emplace(
        "username",
        FieldSchema{
            "username", "string", true, false,
            -INFINITY, INFINITY, 3, 30
        }
    );

    schema.fields.emplace(
        "email",
        FieldSchema{
            "email", "string", true, false,
            -INFINITY, INFINITY, 5, 254
        }
    );

    schema.fields.emplace(
        "age",
        FieldSchema{
            "age", "number", true, false,
            18, 120, 0, 0
        }
    );

    FieldSchema role{
        "role", "string", true, false,
        -INFINITY, INFINITY, 1, 20
    };

    role.allowedValues = {"user", "editor", "admin"};

    schema.fields.emplace("role", role);

    schema.fields.emplace(
        "website",
        FieldSchema{
            "website", "string", false, false,
            -INFINITY, INFINITY, 1, 2048
        }
    );

    schema.fields.emplace(
        "bio",
        FieldSchema{
            "bio", "string", false, false,
            -INFINITY, INFINITY, 0, 500
        }
    );

    return schema;
}

// ============================================================
// 6. REQUEST POLICY
// ============================================================

class RequestPolicy {

private:
    std::set<std::string> registeredEmails;

public:

    bool isEmailAvailable(const std::string& email) const {
        return registeredEmails.find(email) == registeredEmails.end();
    }

    void registerEmail(const std::string& email) {
        if (!isEmailAvailable(email)) {
            throw std::runtime_error("Email already registered.");
        }

        registeredEmails.insert(email);
    }

    std::size_t registeredCount() const {
        return registeredEmails.size();
    }
};

// ============================================================
// 7. STRUCTURED ERROR RESPONSE
// ============================================================

class ResponseFormatter {

public:

    static void print(const ValidationResult& result) {

        if (result.valid) {
            std::cout << "HTTP 201\n";
            std::cout << "success: true\n";
            std::cout << "Validated fields:\n";

            for (const auto& [name, value] : result.data) {
                std::cout << "  " << name << ": ";

                if (std::holds_alternative<std::string>(value)) {
                    std::cout << std::get<std::string>(value);
                } else if (std::holds_alternative<double>(value)) {
                    std::cout << std::get<double>(value);
                } else if (std::holds_alternative<bool>(value)) {
                    std::cout << std::get<bool>(value);
                } else {
                    std::cout << "null";
                }

                std::cout << '\n';
            }

            return;
        }

        std::cout << "HTTP 422\n";
        std::cout << "success: false\n";
        std::cout << "error: VALIDATION_FAILED\n";

        for (const auto& error : result.errors) {
            std::cout
                << "  field=" << error.field
                << " code=" << errorCodeName(error.code)
                << " message=" << error.message
                << '\n';
        }
    }
};

// ============================================================
// 8. CROSS-FIELD VALIDATION
// ============================================================

std::vector<ValidationIssue> validatePassword(
    const std::string& password,
    const std::string& confirmation
) {

    std::vector<ValidationIssue> errors;

    if (password.size() < 12) {
        errors.push_back({
            "password",
            ErrorCode::OUT_OF_RANGE,
            "Password must contain at least 12 characters."
        });
    }

    if (password != confirmation) {
        errors.push_back({
            "confirmPassword",
            ErrorCode::VALIDATION_FAILED,
            "Password confirmation does not match."
        });
    }

    return errors;
}

// ============================================================
// 9. EXECUTABLE TESTS
// ============================================================

void runTests() {

    ValidationEngine engine;
    RequestSchema schema = createUserSchema();

    Request validRequest = {
        {"username", std::string("Atul_Dev")},
        {"email", std::string("ATUL@example.com")},
        {"age", 33.0},
        {"role", std::string("user")}
    };

    ValidationResult valid = engine.validate(validRequest, schema);

    if (!valid.valid) {
        throw std::runtime_error("Valid request was rejected.");
    }

    if (std::get<std::string>(valid.data.at("username")) != "atul_dev") {
        throw std::runtime_error("Username normalization failed.");
    }

    Request invalidRequest = {
        {"username", std::string("ab")},
        {"email", std::string("invalid")},
        {"age", 15.0},
        {"role", std::string("root")},
        {"isAdmin", true}
    };

    ValidationResult invalid = engine.validate(invalidRequest, schema);

    if (invalid.valid || invalid.errors.size() < 4) {
        throw std::runtime_error("Invalid request was not correctly rejected.");
    }

    Request booleanAge = {
        {"username", std::string("valid_user")},
        {"email", std::string("valid@example.com")},
        {"age", true},
        {"role", std::string("user")}
    };

    if (engine.validate(booleanAge, schema).valid) {
        throw std::runtime_error("Boolean incorrectly passed numeric validation.");
    }

    Request nullAge = {
        {"username", std::string("valid_user")},
        {"email", std::string("valid@example.com")},
        {"age", nullptr},
        {"role", std::string("user")}
    };

    if (engine.validate(nullAge, schema).valid) {
        throw std::runtime_error("Null incorrectly passed validation.");
    }

    auto passwordErrors = validatePassword(
        "weak",
        "different"
    );

    if (passwordErrors.size() != 2) {
        throw std::runtime_error("Cross-field validation failed.");
    }

    RequestPolicy policy;

    policy.registerEmail("atul@example.com");

    if (policy.isEmailAvailable("atul@example.com")) {
        throw std::runtime_error("Duplicate email was not detected.");
    }

    std::cout << "All C++17 API validation tests passed.\n";
}

// ============================================================
// 10. APPLICATION ENTRY POINT
// ============================================================

int main() {

    try {

        runTests();

        ValidationEngine engine;
        RequestSchema schema = createUserSchema();

        Request request = {
            {"username", std::string("Atul_Dev")},
            {"email", std::string("atul@example.com")},
            {"age", 33.0},
            {"role", std::string("user")},
            {"bio", std::string("Software engineer")}
        };

        ValidationResult result = engine.validate(request, schema);

        ResponseFormatter::print(result);

        Request rejected = {
            {"username", std::string("ab")},
            {"email", std::string("bad-email")},
            {"age", 16.0},
            {"role", std::string("root")}
        };

        ValidationResult failure = engine.validate(rejected, schema);

        std::cout << "\nRejected request:\n";
        ResponseFormatter::print(failure);

        return 0;

    } catch (const std::exception& error) {

        std::cerr << "Application failure: "
                  << error.what() << '\n';

        return 1;
    }
}
