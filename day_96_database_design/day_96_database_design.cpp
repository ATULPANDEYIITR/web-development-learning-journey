#include <algorithm>
#include <cassert>
#include <cstdint>
#include <exception>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

/*
 * C++17 RELATIONAL DATABASE GOVERNANCE ENGINE
 *
 * Scenario: Customer order management.
 *
 * Implements:
 * - Entity modeling
 * - Primary keys
 * - Foreign keys
 * - One-to-many relationships
 * - Many-to-many relationships
 * - Normalized storage
 * - Unique constraints
 * - Check constraints
 * - Secondary indexes
 * - Atomic transactions
 * - Referential integrity
 * - Query evaluation
 *
 * Storage is in-memory. It models relational behavior rather
 * than implementing a persistent SQL database.
 */

class DatabaseException : public runtime_error {
public:
    using runtime_error::runtime_error;
};

class ConstraintViolation : public DatabaseException {
public:
    using DatabaseException::DatabaseException;
};

class TransactionFailure : public DatabaseException {
public:
    using DatabaseException::DatabaseException;
};

enum class OrderStatus {
    Pending,
    Confirmed,
    Shipped,
    Cancelled
};

string toString(OrderStatus status) {
    switch (status) {
        case OrderStatus::Pending: return "PENDING";
        case OrderStatus::Confirmed: return "CONFIRMED";
        case OrderStatus::Shipped: return "SHIPPED";
        case OrderStatus::Cancelled: return "CANCELLED";
    }
    throw DatabaseException("Invalid order status");
}

struct Customer {
    int id;
    string name;
    string email;
};

struct Category {
    int id;
    string name;
};

struct Product {
    int id;
    int categoryId;
    string name;
    int64_t priceInPaise;
    int stock;
};

struct Order {
    int id;
    int customerId;
    OrderStatus status;
    uint64_t version;
};

struct OrderItem {
    int orderId;
    int productId;
    int quantity;
    int64_t unitPriceInPaise;
};

struct OrderRequestItem {
    int productId;
    int quantity;
};

struct OrderReport {
    int orderId;
    string customerName;
    int lineCount;
    int64_t totalInPaise;
    OrderStatus status;
};

struct DatabaseState {
    map<int, Customer> customers;
    map<int, Category> categories;
    map<int, Product> products;
    map<int, Order> orders;
    map<pair<int, int>, OrderItem> orderItems;

    unordered_map<string, int> customerEmailIndex;
    unordered_map<int, set<int>> productCategoryIndex;
    unordered_map<int, set<int>> customerOrderIndex;

    int nextCustomerId = 1;
    int nextCategoryId = 1;
    int nextProductId = 1;
    int nextOrderId = 1;
};

class Transaction {
private:
    DatabaseState working;
    bool committed = false;

public:
    explicit Transaction(const DatabaseState& original)
        : working(original) {}

    DatabaseState& state() {
        return working;
    }

    const DatabaseState& state() const {
        return working;
    }

    void commit(DatabaseState& destination) {
        if (committed) {
            throw TransactionFailure("Transaction already committed");
        }

        destination = std::move(working);
        committed = true;
    }
};

class RelationalDatabase {
private:
    DatabaseState state;

    static void validateText(
        const string& value,
        const string& field
    ) {
        if (value.empty() || value.size() > 100 ||
            value.find_first_not_of(" \t\n\r") == string::npos) {
            throw ConstraintViolation("Invalid " + field);
        }
    }

    static void validateEmail(const string& email) {
        if (email.size() > 254 ||
            count(email.begin(), email.end(), '@') != 1 ||
            email.find('.') == string::npos ||
            email.find_first_of(" \t\n\r") != string::npos) {
            throw ConstraintViolation("Invalid email address");
        }
    }

    static bool validTransition(
        OrderStatus from,
        OrderStatus to
    ) {
        switch (from) {
            case OrderStatus::Pending:
                return to == OrderStatus::Confirmed ||
                       to == OrderStatus::Cancelled;

            case OrderStatus::Confirmed:
                return to == OrderStatus::Shipped ||
                       to == OrderStatus::Cancelled;

            case OrderStatus::Shipped:
            case OrderStatus::Cancelled:
                return false;
        }

        return false;
    }

    static void validateState(const DatabaseState& db) {
        for (const auto& [id, product] : db.products) {
            if (db.categories.count(product.categoryId) == 0) {
                throw ConstraintViolation("Invalid product category FK");
            }

            if (product.priceInPaise < 0 || product.stock < 0) {
                throw ConstraintViolation("Invalid product values");
            }
        }

        for (const auto& [id, order] : db.orders) {
            if (db.customers.count(order.customerId) == 0) {
                throw ConstraintViolation("Invalid order customer FK");
            }
        }

        for (const auto& [key, item] : db.orderItems) {
            if (db.orders.count(item.orderId) == 0 ||
                db.products.count(item.productId) == 0) {
                throw ConstraintViolation("Invalid order item FK");
            }

            if (item.quantity <= 0 || item.unitPriceInPaise < 0) {
                throw ConstraintViolation("Invalid order item values");
            }
        }
    }

public:
    int addCustomer(const string& name, const string& email) {
        validateText(name, "customer name");
        validateEmail(email);

        if (state.customerEmailIndex.count(email)) {
            throw ConstraintViolation("Duplicate customer email");
        }

        int id = state.nextCustomerId++;

        state.customers.emplace(
            id,
            Customer{id, name, email}
        );

        state.customerEmailIndex.emplace(email, id);

        return id;
    }

    int addCategory(const string& name) {
        validateText(name, "category name");

        for (const auto& [id, category] : state.categories) {
            if (category.name == name) {
                throw ConstraintViolation("Duplicate category");
            }
        }

        int id = state.nextCategoryId++;

        state.categories.emplace(
            id,
            Category{id, name}
        );

        return id;
    }

    int addProduct(
        int categoryId,
        const string& name,
        int64_t priceInPaise,
        int stock
    ) {
        validateText(name, "product name");

        if (state.categories.count(categoryId) == 0) {
            throw ConstraintViolation("Category does not exist");
        }

        if (priceInPaise < 0 || stock < 0) {
            throw ConstraintViolation("Negative price or stock");
        }

        int id = state.nextProductId++;

        state.products.emplace(
            id,
            Product{id, categoryId, name, priceInPaise, stock}
        );

        state.productCategoryIndex[categoryId].insert(id);

        return id;
    }

    int createOrder(
        int customerId,
        const vector<OrderRequestItem>& items
    ) {
        if (state.customers.count(customerId) == 0) {
            throw ConstraintViolation("Customer does not exist");
        }

        if (items.empty()) {
            throw ConstraintViolation("Empty order");
        }

        set<int> uniqueProducts;

        for (const auto& item : items) {
            if (item.quantity <= 0) {
                throw ConstraintViolation("Quantity must be positive");
            }

            if (!uniqueProducts.insert(item.productId).second) {
                throw ConstraintViolation("Duplicate product");
            }

            auto product = state.products.find(item.productId);

            if (product == state.products.end()) {
                throw ConstraintViolation("Product does not exist");
            }

            if (product->second.stock < item.quantity) {
                throw ConstraintViolation("Insufficient stock");
            }
        }

        // Build the complete transaction in an isolated state.
        Transaction transaction(state);
        DatabaseState& working = transaction.state();

        int orderId = working.nextOrderId++;

        working.orders.emplace(
            orderId,
            Order{
                orderId,
                customerId,
                OrderStatus::Pending,
                0
            }
        );

        working.customerOrderIndex[customerId].insert(orderId);

        for (const auto& request : items) {
            Product& product = working.products.at(request.productId);

            working.orderItems.emplace(
                make_pair(orderId, product.id),
                OrderItem{
                    orderId,
                    product.id,
                    request.quantity,
                    product.priceInPaise
                }
            );

            product.stock -= request.quantity;
        }

        validateState(working);
        transaction.commit(state);

        return orderId;
    }

    void changeStatus(int orderId, OrderStatus newStatus) {
        auto found = state.orders.find(orderId);

        if (found == state.orders.end()) {
            throw ConstraintViolation("Order not found");
        }

        if (!validTransition(found->second.status, newStatus)) {
            throw ConstraintViolation("Invalid status transition");
        }

        Transaction transaction(state);
        DatabaseState& working = transaction.state();

        Order& order = working.orders.at(orderId);

        if (newStatus == OrderStatus::Cancelled) {
            for (auto& [key, item] : working.orderItems) {
                if (item.orderId == orderId) {
                    working.products.at(item.productId).stock
                        += item.quantity;
                }
            }
        }

        order.status = newStatus;
        order.version++;

        validateState(working);
        transaction.commit(state);
    }

    optional<OrderReport> getOrderReport(int orderId) const {
        auto orderIt = state.orders.find(orderId);

        if (orderIt == state.orders.end()) {
            return nullopt;
        }

        const Order& order = orderIt->second;
        const Customer& customer = state.customers.at(order.customerId);

        int lines = 0;
        int64_t total = 0;

        auto indexIt = state.orderItems.lower_bound({orderId, 0});

        while (
            indexIt != state.orderItems.end() &&
            indexIt->first.first == orderId
        ) {
            const OrderItem& item = indexIt->second;

            ++lines;
            total += item.unitPriceInPaise * item.quantity;

            ++indexIt;
        }

        return OrderReport{
            orderId,
            customer.name,
            lines,
            total,
            order.status
        };
    }

    vector<int> productsByCategory(int categoryId) const {
        vector<int> result;

        auto found = state.productCategoryIndex.find(categoryId);

        if (found != state.productCategoryIndex.end()) {
            result.assign(
                found->second.begin(),
                found->second.end()
            );
        }

        return result;
    }

    int stockOf(int productId) const {
        auto found = state.products.find(productId);

        if (found == state.products.end()) {
            throw ConstraintViolation("Product not found");
        }

        return found->second.stock;
    }

    void printOrder(const OrderReport& report) const {
        cout << "\nOrder ID: " << report.orderId
             << "\nCustomer: " << report.customerName
             << "\nProduct lines: " << report.lineCount
             << "\nTotal: Rs. "
             << fixed << setprecision(2)
             << static_cast<double>(report.totalInPaise) / 100.0
             << "\nStatus: " << toString(report.status)
             << '\n';
    }

    bool integrityCheck() const {
        try {
            validateState(state);

            // Verify email index consistency.
            for (const auto& [id, customer] : state.customers) {
                auto found = state.customerEmailIndex.find(customer.email);

                if (found == state.customerEmailIndex.end() ||
                    found->second != id) {
                    return false;
                }
            }

            return true;
        } catch (const DatabaseException&) {
            return false;
        }
    }
};

int main() {
    try {
        RelationalDatabase db;

        int customerId = db.addCustomer(
            "Atul Pandey",
            "atul@example.com"
        );

        int categoryId = db.addCategory("Electronics");

        int laptopId = db.addProduct(
            categoryId,
            "Business Laptop",
            6500000,
            10
        );

        int mouseId = db.addProduct(
            categoryId,
            "Wireless Mouse",
            120000,
            20
        );

        cout << "PRODUCTS IN CATEGORY:\n";

        for (int id : db.productsByCategory(categoryId)) {
            cout << "Product ID: " << id << '\n';
        }

        int orderId = db.createOrder(
            customerId,
            {
                {laptopId, 1},
                {mouseId, 2}
            }
        );

        auto report = db.getOrderReport(orderId);

        if (report) {
            db.printOrder(*report);
        }

        db.changeStatus(orderId, OrderStatus::Confirmed);

        cout << "\nUPDATED STATUS: "
             << toString(
                 db.getOrderReport(orderId)->status
             )
             << '\n';

        // Failed transaction must preserve the original inventory.
        int originalStock = db.stockOf(laptopId);

        try {
            db.createOrder(
                customerId,
                {{laptopId, 1000}}
            );
        } catch (const ConstraintViolation& error) {
            cout << "\nEXPECTED FAILURE: "
                 << error.what() << '\n';
        }

        assert(db.stockOf(laptopId) == originalStock);

        // Invalid foreign key.
        try {
            db.addProduct(9999, "Invalid Product", 1000, 5);
        } catch (const ConstraintViolation& error) {
            cout << "FOREIGN KEY FAILURE: "
                 << error.what() << '\n';
        }

        // Invalid state transition.
        try {
            db.changeStatus(orderId, OrderStatus::Pending);
        } catch (const ConstraintViolation& error) {
            cout << "STATE FAILURE: "
                 << error.what() << '\n';
        }

        cout << "\nINTEGRITY CHECK: "
             << (db.integrityCheck() ? "PASSED" : "FAILED")
             << '\n';

        cout << "\nFINAL INVENTORY:\n"
             << "Laptop: " << db.stockOf(laptopId) << '\n'
             << "Mouse: " << db.stockOf(mouseId) << '\n';

    } catch (const exception& error) {
        cerr << "DATABASE ERROR: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
