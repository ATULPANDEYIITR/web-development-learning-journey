#include <algorithm>
#include <cmath>
#include <cctype>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
#include <iomanip>

using namespace std;

// --------------------------------------------------
// HTTP DOMAIN TYPES
// --------------------------------------------------

enum class HttpMethod {
    GET,
    POST,
    PUT,
    PATCH,
    DELETE_METHOD
};

enum class StatusCode {
    OK = 200,
    CREATED = 201,
    NO_CONTENT = 204,
    BAD_REQUEST = 400,
    UNAUTHORIZED = 401,
    FORBIDDEN = 403,
    NOT_FOUND = 404,
    METHOD_NOT_ALLOWED = 405,
    CONFLICT = 409,
    UNPROCESSABLE = 422,
    INTERNAL_ERROR = 500
};

string statusName(StatusCode status) {
    switch (status) {
        case StatusCode::OK: return "OK";
        case StatusCode::CREATED: return "Created";
        case StatusCode::NO_CONTENT: return "No Content";
        case StatusCode::BAD_REQUEST: return "Bad Request";
        case StatusCode::UNAUTHORIZED: return "Unauthorized";
        case StatusCode::FORBIDDEN: return "Forbidden";
        case StatusCode::NOT_FOUND: return "Not Found";
        case StatusCode::METHOD_NOT_ALLOWED:
            return "Method Not Allowed";
        case StatusCode::CONFLICT: return "Conflict";
        case StatusCode::UNPROCESSABLE:
            return "Unprocessable Entity";
        default: return "Internal Server Error";
    }
}

class APIException : public runtime_error {
public:
    StatusCode status;

    APIException(StatusCode code, const string& message)
        : runtime_error(message), status(code) {}
};

// --------------------------------------------------
// PRODUCT RESOURCE
// --------------------------------------------------

struct Product {
    int id;
    string name;
    string category;
    double price;
    int stock;
};

struct ProductInput {
    string name;
    string category;
    double price;
    int stock;
};

void validateProduct(const ProductInput& input) {
    if (input.name.empty() || input.name.size() > 120) {
        throw APIException(
            StatusCode::UNPROCESSABLE,
            "Invalid product name."
        );
    }

    if (input.category.empty()) {
        throw APIException(
            StatusCode::UNPROCESSABLE,
            "Category cannot be empty."
        );
    }

    if (
        !isfinite(input.price) ||
        input.price < 0 ||
        input.price > 10000000
    ) {
        throw APIException(
            StatusCode::UNPROCESSABLE,
            "Invalid product price."
        );
    }

    if (input.stock < 0) {
        throw APIException(
            StatusCode::UNPROCESSABLE,
            "Stock cannot be negative."
        );
    }
}

// --------------------------------------------------
// FILTER AND PAGINATION
// --------------------------------------------------

struct QueryOptions {
    int page = 1;
    int limit = 10;

    optional<string> category;
    optional<double> minPrice;
    optional<double> maxPrice;

    string sortBy = "id";
    string order = "asc";
};

struct PageResult {
    vector<Product> data;
    int page;
    int limit;
    size_t total;
    size_t totalPages;
    bool hasNext;
    bool hasPrevious;
};

// --------------------------------------------------
// RESOURCE REPOSITORY
// --------------------------------------------------

class ProductRepository {
private:
    map<int, Product> products;
    int nextId = 1;

public:

    Product create(const ProductInput& input) {
        validateProduct(input);

        Product product {
            nextId++,
            input.name,
            input.category,
            input.price,
            input.stock
        };

        products.emplace(product.id, product);

        return product;
    }

    Product get(int id) const {
        auto it = products.find(id);

        if (it == products.end()) {
            throw APIException(
                StatusCode::NOT_FOUND,
                "Product does not exist."
            );
        }

        return it->second;
    }

    Product update(
        int id,
        const ProductInput& input
    ) {
        auto it = products.find(id);

        if (it == products.end()) {
            throw APIException(
                StatusCode::NOT_FOUND,
                "Product does not exist."
            );
        }

        validateProduct(input);

        Product updated {
            id,
            input.name,
            input.category,
            input.price,
            input.stock
        };

        it->second = updated;

        return updated;
    }

    void patch(
        int id,
        const map<string, string>& changes
    ) {
        Product current = get(id);

        for (const auto& [field, value] : changes) {

            if (field == "name") {
                current.name = value;
            } else if (field == "category") {
                current.category = value;
            } else if (field == "price") {
                try {
                    size_t used = 0;
                    current.price = stod(value, &used);

                    if (used != value.size()) {
                        throw invalid_argument("Invalid price");
                    }
                } catch (...) {
                    throw APIException(
                        StatusCode::BAD_REQUEST,
                        "Invalid price value."
                    );
                }
            } else if (field == "stock") {
                try {
                    size_t used = 0;
                    current.stock = stoi(value, &used);

                    if (used != value.size()) {
                        throw invalid_argument("Invalid stock");
                    }
                } catch (...) {
                    throw APIException(
                        StatusCode::BAD_REQUEST,
                        "Invalid stock value."
                    );
                }
            } else {
                throw APIException(
                    StatusCode::BAD_REQUEST,
                    "Unsupported resource property."
                );
            }
        }

        validateProduct({
            current.name,
            current.category,
            current.price,
            current.stock
        });

        products.at(id) = current;
    }

    void remove(int id) {
        if (products.erase(id) == 0) {
            throw APIException(
                StatusCode::NOT_FOUND,
                "Product does not exist."
            );
        }
    }

    PageResult list(const QueryOptions& options) const {

        if (options.page < 1) {
            throw APIException(
                StatusCode::BAD_REQUEST,
                "Page must be positive."
            );
        }

        if (options.limit < 1 || options.limit > 100) {
            throw APIException(
                StatusCode::BAD_REQUEST,
                "Limit must be between 1 and 100."
            );
        }

        const set<string> sortable = {
            "id", "name", "category", "price", "stock"
        };

        if (!sortable.count(options.sortBy)) {
            throw APIException(
                StatusCode::BAD_REQUEST,
                "Unsupported sort field."
            );
        }

        if (
            options.order != "asc" &&
            options.order != "desc"
        ) {
            throw APIException(
                StatusCode::BAD_REQUEST,
                "Invalid sort direction."
            );
        }

        if (
            options.minPrice &&
            options.maxPrice &&
            *options.minPrice > *options.maxPrice
        ) {
            throw APIException(
                StatusCode::BAD_REQUEST,
                "Invalid price range."
            );
        }

        vector<Product> filtered;

        for (const auto& [id, product] : products) {

            if (
                options.category &&
                product.category != *options.category
            ) {
                continue;
            }

            if (
                options.minPrice &&
                product.price < *options.minPrice
            ) {
                continue;
            }

            if (
                options.maxPrice &&
                product.price > *options.maxPrice
            ) {
                continue;
            }

            filtered.push_back(product);
        }

        auto comparator = [&](const Product& a, const Product& b) {

            if (options.sortBy == "id") {
                return a.id < b.id;
            }

            if (options.sortBy == "name") {
                return a.name < b.name ||
                    (a.name == b.name && a.id < b.id);
            }

            if (options.sortBy == "category") {
                return a.category < b.category ||
                    (a.category == b.category && a.id < b.id);
            }

            if (options.sortBy == "price") {
                return a.price < b.price ||
                    (a.price == b.price && a.id < b.id);
            }

            return a.stock < b.stock ||
                (a.stock == b.stock && a.id < b.id);
        };

        sort(
            filtered.begin(),
            filtered.end(),
            comparator
        );

        if (options.order == "desc") {
            reverse(filtered.begin(), filtered.end());
        }

        size_t total = filtered.size();

        size_t offset =
            static_cast<size_t>(options.page - 1) *
            static_cast<size_t>(options.limit);

        vector<Product> selected;

        if (offset < total) {
            size_t end = min(
                total,
                offset + static_cast<size_t>(options.limit)
            );

            selected.assign(
                filtered.begin() + offset,
                filtered.begin() + end
            );
        }

        size_t totalPages =
            (total + options.limit - 1) / options.limit;

        return {
            selected,
            options.page,
            options.limit,
            total,
            totalPages,
            offset + options.limit < total,
            options.page > 1
        };
    }
};

// --------------------------------------------------
// HTTP RESPONSE
// --------------------------------------------------

struct HTTPResponse {
    StatusCode status;
    string contentType;
    string body;
};

string escapeJSON(const string& input) {
    string output;

    for (char c : input) {
        switch (c) {
            case '"': output += "\\\""; break;
            case '\\': output += "\\\\"; break;
            case '\n': output += "\\n"; break;
            case '\r': output += "\\r"; break;
            case '\t': output += "\\t"; break;

            default:
                if (static_cast<unsigned char>(c) < 32) {
                    output += '?';
                } else {
                    output += c;
                }
        }
    }

    return output;
}

string productJSON(const Product& product) {
    ostringstream output;

    output << fixed << setprecision(2);

    output
        << "{"
        << "\"id\":" << product.id << ","
        << "\"name\":\"" << escapeJSON(product.name) << "\","
        << "\"category\":\"" << escapeJSON(product.category) << "\","
        << "\"price\":" << product.price << ","
        << "\"stock\":" << product.stock
        << "}";

    return output.str();
}

// --------------------------------------------------
// API SERVICE
// --------------------------------------------------

class ProductAPI {
private:
    ProductRepository repository;

public:

    ProductAPI() {
        repository.create({
            "Laptop Pro", "Electronics", 85000, 12
        });

        repository.create({
            "Office Chair", "Furniture", 12000, 8
        });

        repository.create({
            "Monitor", "Electronics", 22000, 15
        });
    }

    ProductRepository& getRepository() {
        return repository;
    }

    HTTPResponse create(const ProductInput& input) {
        Product product = repository.create(input);

        return {
            StatusCode::CREATED,
            "application/json",
            productJSON(product)
        };
    }

    HTTPResponse retrieve(int id) {
        return {
            StatusCode::OK,
            "application/json",
            productJSON(repository.get(id))
        };
    }

    HTTPResponse replace(
        int id,
        const ProductInput& input
    ) {
        return {
            StatusCode::OK,
            "application/json",
            productJSON(repository.update(id, input))
        };
    }

    HTTPResponse erase(int id) {
        repository.remove(id);

        return {
            StatusCode::NO_CONTENT,
            "application/json",
            ""
        };
    }

    HTTPResponse list(const QueryOptions& options) {
        PageResult result = repository.list(options);

        ostringstream output;

        output << "{\"data\":[";

        for (size_t i = 0; i < result.data.size(); ++i) {
            if (i) output << ",";
            output << productJSON(result.data[i]);
        }

        output
            << "],\"pagination\":{"
            << "\"page\":" << result.page << ","
            << "\"limit\":" << result.limit << ","
            << "\"total\":" << result.total << ","
            << "\"totalPages\":" << result.totalPages << ","
            << "\"hasNext\":"
            << (result.hasNext ? "true" : "false") << ","
            << "\"hasPrevious\":"
            << (result.hasPrevious ? "true" : "false")
            << "}}";

        return {
            StatusCode::OK,
            "application/json",
            output.str()
        };
    }
};

// --------------------------------------------------
// DEMONSTRATION
// --------------------------------------------------

void printResponse(const string& operation,
                   const HTTPResponse& response) {

    cout << "\n" << operation << "\n";

    cout
        << "HTTP "
        << static_cast<int>(response.status)
        << " "
        << statusName(response.status)
        << "\n";

    if (!response.body.empty()) {
        cout << response.body << "\n";
    }
}

void runTests() {
    ProductAPI api;

    Product created = api.getRepository().create({
        "Test Device", "Electronics", 15000, 10
    });

    if (created.id != 4) {
        throw runtime_error("Creation test failed.");
    }

    api.getRepository().patch(
        created.id,
        {{"price", "12000"}, {"stock", "5"}}
    );

    Product updated = api.getRepository().get(created.id);

    if (updated.price != 12000 || updated.stock != 5) {
        throw runtime_error("PATCH test failed.");
    }

    QueryOptions options;
    options.category = "Electronics";
    options.sortBy = "price";
    options.order = "desc";

    PageResult page = api.getRepository().list(options);

    if (page.total == 0) {
        throw runtime_error("Filtering test failed.");
    }

    api.getRepository().remove(created.id);

    bool notFound = false;

    try {
        api.getRepository().get(created.id);
    } catch (const APIException& error) {
        notFound = error.status == StatusCode::NOT_FOUND;
    }

    if (!notFound) {
        throw runtime_error("Deletion test failed.");
    }

    cout << "All C++17 REST API tests passed.\n";
}

int main(int argc, char* argv[]) {

    try {

        if (argc > 1 && string(argv[1]) == "--test") {
            runTests();
            return 0;
        }

        ProductAPI api;

        printResponse(
            "GET /api/v1/products",
            api.list(QueryOptions{})
        );

        printResponse(
            "GET /api/v1/products/1",
            api.retrieve(1)
        );

        printResponse(
            "POST /api/v1/products",
            api.create({
                "Wireless Mouse",
                "Electronics",
                900,
                40
            })
        );

        QueryOptions filtered;
        filtered.category = "Electronics";
        filtered.minPrice = 1000;
        filtered.sortBy = "price";
        filtered.order = "desc";
        filtered.page = 1;
        filtered.limit = 2;

        printResponse(
            "GET /api/v1/products?category=Electronics&min_price=1000&sort_by=price&order=desc",
            api.list(filtered)
        );

        printResponse(
            "DELETE /api/v1/products/2",
            api.erase(2)
        );

        cout << "\nInvalid request demonstration:\n";

        try {
            api.getRepository().get(999);
        } catch (const APIException& error) {
            cout
                << "HTTP "
                << static_cast<int>(error.status)
                << " "
                << error.what()
                << "\n";
        }

    } catch (const exception& error) {
        cerr << "Application failure: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
