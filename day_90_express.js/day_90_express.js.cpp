#include <algorithm>
#include <chrono>
#include <cctype>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * Express.js Request Processing and Governance Engine
 *
 * C++17 standalone simulation of:
 * - HTTP request processing
 * - Middleware execution order
 * - Route matching
 * - Route parameters
 * - Controllers
 * - Authentication
 * - Request validation
 * - Error middleware
 * - HTTP response construction
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic express_engine.cpp -o express_engine
 */

enum class HttpMethod {
    GET,
    POST,
    PUT,
    PATCH,
    DELETE_METHOD
};

enum class RequestState {
    RECEIVED,
    PROCESSING,
    COMPLETED,
    FAILED
};

struct HttpRequest {
    HttpMethod method;
    std::string path;

    std::unordered_map<std::string, std::string> headers;
    std::unordered_map<std::string, std::string> body;
    std::unordered_map<std::string, std::string> params;
    std::unordered_map<std::string, std::string> context;

    RequestState state = RequestState::RECEIVED;
    std::string requestId;
};

struct HttpResponse {
    int statusCode = 200;

    std::map<std::string, std::string> headers;

    std::string body;
};

class HttpException : public std::runtime_error {

public:
    int statusCode;
    std::string errorCode;

    HttpException(
        int status,
        const std::string& message,
        const std::string& code
    )
        : std::runtime_error(message),
          statusCode(status),
          errorCode(code) {}
};

// -------------------------------------------------------
// Utility Functions
// -------------------------------------------------------

std::string methodName(HttpMethod method) {

    switch (method) {
        case HttpMethod::GET: return "GET";
        case HttpMethod::POST: return "POST";
        case HttpMethod::PUT: return "PUT";
        case HttpMethod::PATCH: return "PATCH";
        case HttpMethod::DELETE_METHOD: return "DELETE";
    }

    return "UNKNOWN";
}

std::string jsonEscape(const std::string& value) {

    std::ostringstream output;

    for (unsigned char c : value) {

        switch (c) {

            case '"':
                output << "\\\"";
                break;

            case '\\':
                output << "\\\\";
                break;

            case '\n':
                output << "\\n";
                break;

            case '\r':
                output << "\\r";
                break;

            case '\t':
                output << "\\t";
                break;

            default:
                if (c < 32) {
                    output << '?';
                } else {
                    output << static_cast<char>(c);
                }
        }
    }

    return output.str();
}

std::string trim(const std::string& value) {

    const auto first = value.find_first_not_of(" \t\n\r");

    if (first == std::string::npos) {
        return "";
    }

    const auto last = value.find_last_not_of(" \t\n\r");

    return value.substr(first, last - first + 1);
}

bool validEmail(const std::string& email) {

    static const std::regex pattern(
        R"(^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$)"
    );

    return std::regex_match(email, pattern);
}

std::string serializeUser(
    int id,
    const std::string& name,
    const std::string& email
) {

    std::ostringstream output;

    output
        << "{\"id\":" << id
        << ",\"name\":\"" << jsonEscape(name)
        << "\",\"email\":\"" << jsonEscape(email)
        << "\"}";

    return output.str();
}

// -------------------------------------------------------
// Domain Repository
// -------------------------------------------------------

struct User {
    int id;
    std::string name;
    std::string email;
};

class UserRepository {

private:

    std::map<int, User> users;
    int nextId = 1;

public:

    User create(
        const std::string& name,
        const std::string& email
    ) {

        for (const auto& entry : users) {

            if (entry.second.email == email) {

                throw HttpException(
                    409,
                    "Email already exists",
                    "DUPLICATE_EMAIL"
                );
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

    std::optional<User> find(int id) const {

        auto iterator = users.find(id);

        if (iterator == users.end()) {
            return std::nullopt;
        }

        return iterator->second;
    }

    std::vector<User> findAll() const {

        std::vector<User> result;

        for (const auto& entry : users) {
            result.push_back(entry.second);
        }

        return result;
    }

    bool remove(int id) {
        return users.erase(id) > 0;
    }
};

// -------------------------------------------------------
// Controller Layer
// -------------------------------------------------------

class UserController {

private:

    UserRepository& repository;

    static int parseId(const std::string& value) {

        if (value.empty() ||
            !std::all_of(
                value.begin(),
                value.end(),
                [](unsigned char c) {
                    return std::isdigit(c);
                }
            )) {

            throw HttpException(
                400,
                "Invalid user ID",
                "INVALID_PARAMETER"
            );
        }

        try {

            std::size_t consumed = 0;

            int id = std::stoi(value, &consumed);

            if (consumed != value.size() || id <= 0) {
                throw std::invalid_argument("Invalid ID");
            }

            return id;

        } catch (const std::exception&) {

            throw HttpException(
                400,
                "User ID is outside the supported range",
                "INVALID_PARAMETER"
            );
        }
    }

public:

    explicit UserController(UserRepository& repo)
        : repository(repo) {}

    HttpResponse create(const HttpRequest& request) {

        auto nameIt = request.body.find("name");
        auto emailIt = request.body.find("email");

        if (nameIt == request.body.end() ||
            emailIt == request.body.end()) {

            throw HttpException(
                400,
                "Name and email are required",
                "VALIDATION_ERROR"
            );
        }

        std::string name = trim(nameIt->second);
        std::string email = trim(emailIt->second);

        if (name.empty() || name.size() > 100) {

            throw HttpException(
                400,
                "Name must contain 1 to 100 characters",
                "VALIDATION_ERROR"
            );
        }

        if (email.size() > 254 || !validEmail(email)) {

            throw HttpException(
                400,
                "Invalid email address",
                "VALIDATION_ERROR"
            );
        }

        std::transform(
            email.begin(),
            email.end(),
            email.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::tolower(c));
            }
        );

        User user = repository.create(name, email);

        return {
            201,
            {
                {"Content-Type", "application/json"}
            },
            "{\"success\":true,\"data\":" +
                serializeUser(user.id, user.name, user.email) +
                "}"
        };
    }

    HttpResponse get(const HttpRequest& request) {

        int id = parseId(request.params.at("id"));

        auto user = repository.find(id);

        if (!user) {
            throw HttpException(
                404,
                "User does not exist",
                "NOT_FOUND"
            );
        }

        return {
            200,
            {{"Content-Type", "application/json"}},
            "{\"success\":true,\"data\":" +
                serializeUser(
                    user->id,
                    user->name,
                    user->email
                ) + "}"
        };
    }

    HttpResponse list(const HttpRequest&) {

        auto users = repository.findAll();

        std::ostringstream output;

        output << "{\"success\":true,\"count\":"
               << users.size()
               << ",\"data\":[";

        for (std::size_t i = 0; i < users.size(); ++i) {

            if (i > 0) {
                output << ",";
            }

            const auto& user = users[i];

            output << serializeUser(
                user.id,
                user.name,
                user.email
            );
        }

        output << "]}";

        return {
            200,
            {{"Content-Type", "application/json"}},
            output.str()
        };
    }

    HttpResponse remove(const HttpRequest& request) {

        int id = parseId(request.params.at("id"));

        if (!repository.remove(id)) {

            throw HttpException(
                404,
                "User does not exist",
                "NOT_FOUND"
            );
        }

        return {
            200,
            {{"Content-Type", "application/json"}},
            "{\"success\":true,\"message\":\"User deleted\"}"
        };
    }
};

// -------------------------------------------------------
// Router
// -------------------------------------------------------

struct Route {

    HttpMethod method;
    std::string path;

    std::vector<std::string> segments;

    std::function<HttpResponse(const HttpRequest&)> handler;
};

class Router {

private:

    std::vector<Route> routes;

    static std::vector<std::string> split(
        const std::string& path
    ) {

        std::vector<std::string> result;

        std::stringstream stream(path);
        std::string segment;

        while (std::getline(stream, segment, '/')) {

            if (!segment.empty()) {
                result.push_back(segment);
            }
        }

        return result;
    }

public:

    void add(
        HttpMethod method,
        const std::string& path,
        std::function<HttpResponse(const HttpRequest&)> handler
    ) {

        auto segments = split(path);

        routes.push_back({
            method,
            path,
            segments,
            std::move(handler)
        });
    }

    HttpResponse dispatch(HttpRequest& request) const {

        auto incoming = split(request.path);

        for (const auto& route : routes) {

            if (route.method != request.method ||
                route.segments.size() != incoming.size()) {
                continue;
            }

            bool matches = true;

            auto params = request.params;

            for (std::size_t i = 0; i < incoming.size(); ++i) {

                const std::string& expected = route.segments[i];
                const std::string& actual = incoming[i];

                if (!expected.empty() && expected[0] == ':') {

                    params[expected.substr(1)] = actual;

                } else if (expected != actual) {

                    matches = false;
                    break;
                }
            }

            if (matches) {
                request.params = std::move(params);
                return route.handler(request);
            }
        }

        throw HttpException(
            404,
            "Route not found",
            "NOT_FOUND"
        );
    }
};

// -------------------------------------------------------
// Middleware
// -------------------------------------------------------

using Next = std::function<HttpResponse()>;

using Middleware = std::function<
    HttpResponse(HttpRequest&, const Next&)
>;

HttpResponse requestIdMiddleware(
    HttpRequest& request,
    const Next& next
) {

    auto response = next();

    response.headers["X-Request-ID"] = request.requestId;

    return response;
}

HttpResponse securityMiddleware(
    HttpRequest& request,
    const Next& next
) {

    auto response = next();

    response.headers["X-Content-Type-Options"] = "nosniff";
    response.headers["X-Frame-Options"] = "DENY";

    return response;
}

HttpResponse authenticationMiddleware(
    HttpRequest& request,
    const Next& next
) {

    if (request.path.find("/admin") == 0) {

        auto iterator = request.headers.find("authorization");

        if (iterator == request.headers.end() ||
            iterator->second != "Bearer demo-admin-token") {

            throw HttpException(
                401,
                "Authentication required",
                "UNAUTHORIZED"
            );
        }

        request.context["role"] = "admin";
    }

    return next();
}

// -------------------------------------------------------
// Express-Style Application
// -------------------------------------------------------

class ExpressApplication {

private:

    Router router;
    UserRepository repository;
    UserController controller;

    std::vector<Middleware> middleware;

    HttpResponse execute(
        HttpRequest& request,
        std::size_t index
    ) {

        if (index == middleware.size()) {
            return router.dispatch(request);
        }

        return middleware[index](
            request,
            [this, &request, index]() {
                return execute(request, index + 1);
            }
        );
    }

    HttpResponse errorHandler(
        const HttpRequest& request,
        const HttpException& error
    ) const {

        return {
            error.statusCode,
            {
                {"Content-Type", "application/json"},
                {"X-Request-ID", request.requestId}
            },
            "{\"success\":false,\"error\":{\"code\":\"" +
                jsonEscape(error.errorCode) +
                "\",\"message\":\"" +
                jsonEscape(error.what()) +
                "\"},\"requestId\":\"" +
                jsonEscape(request.requestId) +
                "\"}"
        };
    }

    HttpResponse internalError(
        const HttpRequest& request
    ) const {

        return {
            500,
            {
                {"Content-Type", "application/json"},
                {"X-Request-ID", request.requestId}
            },
            "{\"success\":false,\"error\":{\"code\":\"INTERNAL_ERROR\","
            "\"message\":\"Internal server error\"}}"
        };
    }

public:

    ExpressApplication()
        : controller(repository) {

        router.add(
            HttpMethod::GET,
            "/api/users",
            [this](const HttpRequest& request) {
                return controller.list(request);
            }
        );

        router.add(
            HttpMethod::POST,
            "/api/users",
            [this](const HttpRequest& request) {
                return controller.create(request);
            }
        );

        router.add(
            HttpMethod::GET,
            "/api/users/:id",
            [this](const HttpRequest& request) {
                return controller.get(request);
            }
        );

        router.add(
            HttpMethod::DELETE_METHOD,
            "/api/users/:id",
            [this](const HttpRequest& request) {
                return controller.remove(request);
            }
        );

        router.add(
            HttpMethod::GET,
            "/admin/dashboard",
            [](const HttpRequest&) {
                return HttpResponse{
                    200,
                    {{"Content-Type", "application/json"}},
                    "{\"success\":true,\"message\":\"Admin access granted\"}"
                };
            }
        );

        middleware.push_back(requestIdMiddleware);
        middleware.push_back(securityMiddleware);
        middleware.push_back(authenticationMiddleware);
    }

    HttpResponse handle(HttpRequest request) {

        request.state = RequestState::PROCESSING;

        try {

            HttpResponse response = execute(request, 0);

            request.state = RequestState::COMPLETED;

            return response;

        } catch (const HttpException& error) {

            request.state = RequestState::FAILED;

            return errorHandler(request, error);

        } catch (const std::exception&) {

            request.state = RequestState::FAILED;

            return internalError(request);
        }
    }
};

// -------------------------------------------------------
// Test Harness
// -------------------------------------------------------

void runRequest(
    ExpressApplication& app,
    HttpMethod method,
    const std::string& path,
    std::unordered_map<std::string, std::string> body = {},
    std::unordered_map<std::string, std::string> headers = {}
) {

    static int requestNumber = 1;

    HttpRequest request{
        method,
        path,
        std::move(headers),
        std::move(body),
        {},
        {},
        RequestState::RECEIVED,
        "REQ-" + std::to_string(requestNumber++)
    };

    HttpResponse response = app.handle(std::move(request));

    std::cout
        << std::left
        << std::setw(7)
        << methodName(method)
        << std::setw(30)
        << path
        << " HTTP "
        << response.statusCode
        << "\n"
        << response.body
        << "\n\n";
}

int main() {

    try {

        ExpressApplication app;

        std::cout << "EXPRESS REQUEST PIPELINE\n";
        std::cout << "========================\n\n";

        runRequest(
            app,
            HttpMethod::POST,
            "/api/users",
            {
                {"name", "Atul Pandey"},
                {"email", "atul@example.com"}
            }
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/api/users"
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/api/users/1"
        );

        runRequest(
            app,
            HttpMethod::POST,
            "/api/users",
            {
                {"name", ""},
                {"email", "invalid"}
            }
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/api/users/999"
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/admin/dashboard"
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/admin/dashboard",
            {},
            {
                {"authorization", "Bearer demo-admin-token"}
            }
        );

        runRequest(
            app,
            HttpMethod::DELETE_METHOD,
            "/api/users/1"
        );

        runRequest(
            app,
            HttpMethod::GET,
            "/unknown"
        );

        std::cout << "Execution completed successfully.\n";

    } catch (const std::exception& error) {

        std::cerr
            << "Fatal application error: "
            << error.what()
            << '\n';

        return 1;
    }

    return 0;
}
