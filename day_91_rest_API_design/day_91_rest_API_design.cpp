#include <algorithm>
#include <cmath>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

/*
 * REST API Resource and Request Processing Engine
 *
 * Standard: C++17
 * Dependencies: Standard Library
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic rest_api.cpp -o rest_api
 *
 * Run:
 * ./rest_api
 */

enum class HttpMethod {
    GET,
    POST,
    PUT,
    PATCH,
    DELETE
};

enum class HttpStatus {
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

enum class ResourceState {
    ACTIVE,
    DELETED
};

struct ApiException : public std::runtime_error {

    HttpStatus status;

    ApiException(HttpStatus statusCode, const std::string& message)
        : std::runtime_error(message), status(statusCode) {}
};


// ---------------------------------------------------------
// Domain Model
// ---------------------------------------------------------

struct Product {

    std::string id;
    std::string name;
    std::string category;

    double price = 0.0;
    int stock = 0;

    std::uint64_t version = 1;

    ResourceState state = ResourceState::ACTIVE;
};

struct ProductInput {

    std::optional<std::string> name;
    std::optional<std::string> category;
    std::optional<double> price;
    std::optional<int> stock;
};

struct QueryOptions {

    int page = 1;
    int pageSize = 10;

    std::optional<std::string> category;
    std::optional<std::string> search;

    std::optional<double> minimumPrice;
    std::optional<double> maximumPrice;

    std::string sortBy = "price";
    std::string order = "asc";
};

struct PageResult {

    std::vector<Product> records;

    int page = 1;
    int pageSize = 10;

    std::size_t totalItems = 0;
    std::size_t totalPages = 0;
};


// ---------------------------------------------------------
// String Utilities
// ---------------------------------------------------------

std::string lowercase(std::string value) {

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

bool containsIgnoreCase(
    const std::string& source,
    const std::string& term
) {

    return lowercase(source).find(lowercase(term)) != std::string::npos;
}


// ---------------------------------------------------------
// Input Validation
// ---------------------------------------------------------

class ProductValidator {

public:

    static void validateText(
        const std::optional<std::string>& value,
        const std::string& field
    ) {

        if (!value.has_value()) {
            return;
        }

        if (value->empty() || value->size() > 120) {
            throw ApiException(
                HttpStatus::UNPROCESSABLE,
                field + " must contain 1 to 120 characters"
            );
        }
    }

    static void validateNumber(
        const std::optional<double>& value
    ) {

        if (!value.has_value()) {
            return;
        }

        if (
            !std::isfinite(*value) ||
            *value < 0 ||
            *value > 1'000'000'000
        ) {
            throw ApiException(
                HttpStatus::UNPROCESSABLE,
                "Invalid product price"
            );
        }
    }

    static void validateStock(
        const std::optional<int>& value
    ) {

        if (!value.has_value()) {
            return;
        }

        if (*value < 0 || *value > 1'000'000) {
            throw ApiException(
                HttpStatus::UNPROCESSABLE,
                "Invalid stock quantity"
            );
        }
    }

    static void validateCreate(const ProductInput& input) {

        if (
            !input.name ||
            !input.category ||
            !input.price ||
            !input.stock
        ) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "All product fields are required"
            );
        }

        validateText(input.name, "name");
        validateText(input.category, "category");
        validateNumber(input.price);
        validateStock(input.stock);
    }

    static void validatePatch(const ProductInput& input) {

        if (
            !input.name &&
            !input.category &&
            !input.price &&
            !input.stock
        ) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "PATCH must contain at least one field"
            );
        }

        validateText(input.name, "name");
        validateText(input.category, "category");
        validateNumber(input.price);
        validateStock(input.stock);
    }
};


// ---------------------------------------------------------
// Resource Repository
// ---------------------------------------------------------

class ProductRepository {

private:

    std::map<std::string, Product> products;

    std::uint64_t nextId = 1000;

    std::string generateId() {
        return "PRD-" + std::to_string(nextId++);
    }

public:

    Product create(const ProductInput& input) {

        ProductValidator::validateCreate(input);

        Product product;

        product.id = generateId();
        product.name = *input.name;
        product.category = *input.category;
        product.price = *input.price;
        product.stock = *input.stock;

        products.emplace(product.id, product);

        return product;
    }

    const Product& get(const std::string& id) const {

        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product not found"
            );
        }

        if (iterator->second.state == ResourceState::DELETED) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product has been deleted"
            );
        }

        return iterator->second;
    }

    Product update(
        const std::string& id,
        const ProductInput& input,
        std::optional<std::uint64_t> expectedVersion,
        bool replace
    ) {

        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product not found"
            );
        }

        Product& product = iterator->second;

        if (product.state == ResourceState::DELETED) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product has been deleted"
            );
        }

        if (
            expectedVersion &&
            *expectedVersion != product.version
        ) {
            throw ApiException(
                HttpStatus::CONFLICT,
                "Concurrent modification detected"
            );
        }

        if (replace) {
            ProductValidator::validateCreate(input);
        } else {
            ProductValidator::validatePatch(input);
        }

        // Validate before modifying the stored object.
        Product updated = product;

        if (input.name) updated.name = *input.name;
        if (input.category) updated.category = *input.category;
        if (input.price) updated.price = *input.price;
        if (input.stock) updated.stock = *input.stock;

        updated.version++;

        product = updated;

        return product;
    }

    void remove(const std::string& id) {

        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product not found"
            );
        }

        if (iterator->second.state == ResourceState::DELETED) {
            throw ApiException(
                HttpStatus::NOT_FOUND,
                "Product already deleted"
            );
        }

        iterator->second.state = ResourceState::DELETED;
        iterator->second.version++;
    }

    PageResult query(const QueryOptions& options) const {

        if (options.page < 1 || options.pageSize < 1 ||
            options.pageSize > 100) {

            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Invalid pagination parameters"
            );
        }

        if (
            options.minimumPrice &&
            *options.minimumPrice < 0
        ) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Minimum price cannot be negative"
            );
        }

        if (
            options.maximumPrice &&
            *options.maximumPrice < 0
        ) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Maximum price cannot be negative"
            );
        }

        if (
            options.minimumPrice &&
            options.maximumPrice &&
            *options.minimumPrice > *options.maximumPrice
        ) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Minimum price exceeds maximum price"
            );
        }

        const std::set<std::string> allowedSortFields = {
            "name",
            "category",
            "price",
            "stock",
            "id"
        };

        if (!allowedSortFields.count(options.sortBy)) {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Unsupported sort field"
            );
        }

        if (options.order != "asc" && options.order != "desc") {
            throw ApiException(
                HttpStatus::BAD_REQUEST,
                "Invalid sort direction"
            );
        }

        std::vector<Product> filtered;

        // Filtering occurs before pagination.
        for (const auto& entry : products) {

            const Product& product = entry.second;

            if (product.state != ResourceState::ACTIVE) {
                continue;
            }

            if (
                options.category &&
                lowercase(product.category) != lowercase(*options.category)
            ) {
                continue;
            }

            if (
                options.search &&
                !containsIgnoreCase(product.name, *options.search) &&
                !containsIgnoreCase(product.category, *options.search)
            ) {
                continue;
            }

            if (
                options.minimumPrice &&
                product.price < *options.minimumPrice
            ) {
                continue;
            }

            if (
                options.maximumPrice &&
                product.price > *options.maximumPrice
            ) {
                continue;
            }

            filtered.push_back(product);
        }

        auto comparator = [&](const Product& a, const Product& b) {

            int result = 0;

            if (options.sortBy == "name") {
                result = a.name.compare(b.name);
            } else if (options.sortBy == "category") {
                result = a.category.compare(b.category);
            } else if (options.sortBy == "price") {
                result = a.price < b.price ? -1 :
                         a.price > b.price ? 1 : 0;
            } else if (options.sortBy == "stock") {
                result = a.stock < b.stock ? -1 :
                         a.stock > b.stock ? 1 : 0;
            } else {
                result = a.id.compare(b.id);
            }

            if (result == 0) {
                result = a.id.compare(b.id);
            }

            return options.order == "asc"
                ? result < 0
                : result > 0;
        };

        std::sort(filtered.begin(), filtered.end(), comparator);

        PageResult result;

        result.page = options.page;
        result.pageSize = options.pageSize;
        result.totalItems = filtered.size();

        result.totalPages =
            (result.totalItems + options.pageSize - 1)
            / options.pageSize;

        const std::size_t start =
            static_cast<std::size_t>(options.page - 1)
            * static_cast<std::size_t>(options.pageSize);

        if (start < filtered.size()) {

            const std::size_t end = std::min(
                start + static_cast<std::size_t>(options.pageSize),
                filtered.size()
            );

            result.records.insert(
                result.records.end(),
                filtered.begin() + start,
                filtered.begin() + end
            );
        }

        return result;
    }

    std::size_t count() const {
        return products.size();
    }
};


// ---------------------------------------------------------
// HTTP Request and Response Model
// ---------------------------------------------------------

struct HttpRequest {

    HttpMethod method;
    std::string resource;
    std::string resourceId;
    ProductInput body;

    std::optional<std::uint64_t> expectedVersion;
};

struct HttpResponse {

    HttpStatus status;
    std::string message;
    std::optional<Product> product;
};


// ---------------------------------------------------------
// REST Controller
// ---------------------------------------------------------

class ProductController {

private:

    ProductRepository repository;

public:

    HttpResponse handle(const HttpRequest& request) {

        try {

            if (request.resource != "products") {
                throw ApiException(
                    HttpStatus::NOT_FOUND,
                    "Unknown resource"
                );
            }

            switch (request.method) {

                case HttpMethod::POST: {

                    Product product = repository.create(request.body);

                    return {
                        HttpStatus::CREATED,
                        "Product created",
                        product
                    };
                }

                case HttpMethod::GET: {

                    if (request.resourceId.empty()) {
                        throw ApiException(
                            HttpStatus::BAD_REQUEST,
                            "Resource identifier required"
                        );
                    }

                    Product product = repository.get(request.resourceId);

                    return {
                        HttpStatus::OK,
                        "Product retrieved",
                        product
                    };
                }

                case HttpMethod::PUT: {

                    Product product = repository.update(
                        request.resourceId,
                        request.body,
                        request.expectedVersion,
                        true
                    );

                    return {
                        HttpStatus::OK,
                        "Product replaced",
                        product
                    };
                }

                case HttpMethod::PATCH: {

                    Product product = repository.update(
                        request.resourceId,
                        request.body,
                        request.expectedVersion,
                        false
                    );

                    return {
                        HttpStatus::OK,
                        "Product partially updated",
                        product
                    };
                }

                case HttpMethod::DELETE: {

                    repository.remove(request.resourceId);

                    return {
                        HttpStatus::NO_CONTENT,
                        "Product deleted",
                        std::nullopt
                    };
                }
            }

            throw ApiException(
                HttpStatus::METHOD_NOT_ALLOWED,
                "Unsupported HTTP method"
            );

        } catch (const ApiException& error) {

            return {
                error.status,
                error.what(),
                std::nullopt
            };
        }
    }

    ProductRepository& getRepository() {
        return repository;
    }
};


// ---------------------------------------------------------
// Output Utilities
// ---------------------------------------------------------

std::string statusName(HttpStatus status) {

    return std::to_string(static_cast<int>(status));
}

void printProduct(const Product& product) {

    std::cout
        << product.id
        << " | "
        << product.name
        << " | "
        << product.category
        << " | "
        << std::fixed
        << std::setprecision(2)
        << product.price
        << " | "
        << product.stock
        << " | Version "
        << product.version
        << '\n';
}

void printResponse(const HttpResponse& response) {

    std::cout
        << "HTTP "
        << statusName(response.status)
        << " : "
        << response.message
        << '\n';

    if (response.product) {
        printProduct(*response.product);
    }
}


// ---------------------------------------------------------
// Demonstration
// ---------------------------------------------------------

int main() {

    try {

        ProductController controller;

        HttpRequest createRequest{
            HttpMethod::POST,
            "products",
            "",
            {
                "Enterprise Server",
                "Hardware",
                125000.00,
                8
            },
            std::nullopt
        };

        HttpResponse created = controller.handle(createRequest);

        printResponse(created);

        if (!created.product) {
            throw std::runtime_error("Product creation failed");
        }

        const std::string id = created.product->id;

        HttpRequest getRequest{
            HttpMethod::GET,
            "products",
            id,
            {},
            std::nullopt
        };

        printResponse(controller.handle(getRequest));

        HttpRequest patchRequest{
            HttpMethod::PATCH,
            "products",
            id,
            {
                std::nullopt,
                std::nullopt,
                std::nullopt,
                20
            },
            1
        };

        printResponse(controller.handle(patchRequest));

        // A stale version must not overwrite a newer resource.
        HttpRequest conflictingRequest{
            HttpMethod::PATCH,
            "products",
            id,
            {
                std::nullopt,
                std::nullopt,
                130000.00,
                std::nullopt
            },
            1
        };

        printResponse(controller.handle(conflictingRequest));

        // Query demonstrates filtering, sorting, and pagination.
        ProductRepository& repository = controller.getRepository();

        repository.create({
            "Security Appliance",
            "Security",
            85000.00,
            15
        });

        repository.create({
            "Cloud Monitoring License",
            "Software",
            15000.00,
            50
        });

        QueryOptions options;

        options.page = 1;
        options.pageSize = 2;
        options.minimumPrice = 10000;
        options.maximumPrice = 130000;
        options.sortBy = "price";
        options.order = "asc";

        PageResult page = repository.query(options);

        std::cout << "\nPaginated product listing\n";

        std::cout
            << "Page: " << page.page
            << ", Total items: " << page.totalItems
            << ", Total pages: " << page.totalPages
            << '\n';

        for (const Product& product : page.records) {
            printProduct(product);
        }

        HttpRequest deleteRequest{
            HttpMethod::DELETE,
            "products",
            id,
            {},
            std::nullopt
        };

        printResponse(controller.handle(deleteRequest));

        printResponse(controller.handle(getRequest));

        // Invalid creation must be rejected.
        HttpRequest invalidRequest{
            HttpMethod::POST,
            "products",
            "",
            {
                "Invalid Product",
                "Hardware",
                -100.0,
                5
            },
            std::nullopt
        };

        printResponse(controller.handle(invalidRequest));

        std::cout << "\nREST API engine completed.\n";

    } catch (const std::exception& error) {

        std::cerr
            << "Fatal application error: "
            << error.what()
            << '\n';

        return 1;
    }

    return 0;
}
