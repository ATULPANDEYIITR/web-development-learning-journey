#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

using namespace std;

/*
 * SQL FUNDAMENTALS
 * C++17 inventory query and transaction engine.
 *
 * Models relational operations using STL containers.
 * Run:
 * g++ -std=c++17 -O2 sql_fundamentals.cpp -o sql_fundamentals
 * ./sql_fundamentals
 */

enum class Category {
    Electronics,
    Furniture,
    Stationery
};

string categoryName(Category category) {
    switch (category) {
        case Category::Electronics: return "Electronics";
        case Category::Furniture: return "Furniture";
        case Category::Stationery: return "Stationery";
    }

    throw invalid_argument("Unknown category.");
}

struct Product {
    int id;
    string name;
    Category category;
    double price;
    int stock;
};

struct Filter {
    optional<double> minimumPrice;
    optional<double> maximumPrice;
    optional<int> minimumStock;
    optional<Category> category;
};

struct GroupStatistics {
    int productCount = 0;
    long long totalStock = 0;
    double totalValue = 0;
    double totalPrice = 0;
};

class InventoryDatabase {
private:
    map<int, Product> products;
    set<Category> categories;
    int nextId = 1;

    void validate(const Product& product) const {
        if (product.name.empty()) {
            throw invalid_argument("Product name is required.");
        }

        if (categories.find(product.category) == categories.end()) {
            throw invalid_argument("Unknown category.");
        }

        if (!isfinite(product.price) || product.price < 0) {
            throw invalid_argument("Price must be non-negative.");
        }

        if (product.stock < 0) {
            throw invalid_argument("Stock cannot be negative.");
        }
    }

    static bool matches(
        const Product& product,
        const Filter& filter
    ) {
        if (
            filter.minimumPrice &&
            product.price < *filter.minimumPrice
        ) {
            return false;
        }

        if (
            filter.maximumPrice &&
            product.price > *filter.maximumPrice
        ) {
            return false;
        }

        if (
            filter.minimumStock &&
            product.stock < *filter.minimumStock
        ) {
            return false;
        }

        if (
            filter.category &&
            product.category != *filter.category
        ) {
            return false;
        }

        return true;
    }

public:
    void insertCategory(Category category) {
        if (!categories.insert(category).second) {
            throw runtime_error("Category already exists.");
        }
    }

    // INSERT
    int insert(
        string name,
        Category category,
        double price,
        int stock
    ) {
        Product product{
            nextId,
            move(name),
            category,
            price,
            stock
        };

        validate(product);

        products.emplace(nextId, product);

        return nextId++;
    }

    // SELECT
    vector<Product> selectAll() const {
        vector<Product> result;

        result.reserve(products.size());

        for (const auto& [id, product] : products) {
            result.push_back(product);
        }

        return result;
    }

    // WHERE
    vector<Product> selectWhere(const Filter& filter) const {
        if (
            filter.minimumPrice &&
            *filter.minimumPrice < 0
        ) {
            throw invalid_argument("Invalid minimum price.");
        }

        if (
            filter.maximumPrice &&
            *filter.maximumPrice < 0
        ) {
            throw invalid_argument("Invalid maximum price.");
        }

        if (
            filter.minimumPrice &&
            filter.maximumPrice &&
            *filter.minimumPrice > *filter.maximumPrice
        ) {
            throw invalid_argument("Invalid price range.");
        }

        if (
            filter.minimumStock &&
            *filter.minimumStock < 0
        ) {
            throw invalid_argument("Invalid stock filter.");
        }

        vector<Product> result;

        for (const auto& [id, product] : products) {
            if (matches(product, filter)) {
                result.push_back(product);
            }
        }

        return result;
    }

    // ORDER BY
    vector<Product> orderByPrice(
        bool descending = false
    ) const {
        vector<Product> result = selectAll();

        sort(
            result.begin(),
            result.end(),
            [descending](const Product& a, const Product& b) {
                if (a.price != b.price) {
                    return descending
                        ? a.price > b.price
                        : a.price < b.price;
                }

                return a.id < b.id;
            }
        );

        return result;
    }

    // GROUP BY
    map<Category, GroupStatistics> groupByCategory() const {
        map<Category, GroupStatistics> groups;

        for (Category category : categories) {
            groups.emplace(category, GroupStatistics{});
        }

        for (const auto& [id, product] : products) {
            auto& group = groups.at(product.category);

            ++group.productCount;
            group.totalStock += product.stock;
            group.totalValue += product.price * product.stock;
            group.totalPrice += product.price;
        }

        return groups;
    }

    // UPDATE
    void updateStock(int id, int newStock) {
        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw runtime_error("Product does not exist.");
        }

        if (newStock < 0) {
            throw invalid_argument("Stock cannot be negative.");
        }

        iterator->second.stock = newStock;
    }

    void updatePrice(int id, double newPrice) {
        auto iterator = products.find(id);

        if (iterator == products.end()) {
            throw runtime_error("Product does not exist.");
        }

        if (!isfinite(newPrice) || newPrice < 0) {
            throw invalid_argument("Invalid price.");
        }

        iterator->second.price =
            round(newPrice * 100.0) / 100.0;
    }

    // DELETE
    void deleteProduct(int id) {
        if (products.erase(id) == 0) {
            throw runtime_error("Product does not exist.");
        }
    }

    // DELETE with condition
    size_t deleteOutOfStock() {
        size_t deleted = 0;

        for (auto iterator = products.begin();
             iterator != products.end();) {

            if (iterator->second.stock == 0) {
                iterator = products.erase(iterator);
                ++deleted;
            } else {
                ++iterator;
            }
        }

        return deleted;
    }

    /*
     * Strong exception guarantee:
     * Work on a temporary copy and replace the original
     * state only after all operations succeed.
     */
    template <typename Function>
    void transaction(Function operation) {
        InventoryDatabase temporary = *this;

        operation(temporary);

        *this = move(temporary);
    }
};

void printProducts(
    const string& title,
    const vector<Product>& products
) {
    cout << "\n" << title << "\n";

    cout << left
         << setw(6) << "ID"
         << setw(22) << "NAME"
         << setw(16) << "CATEGORY"
         << setw(14) << "PRICE"
         << "STOCK\n";

    cout << string(72, '-') << "\n";

    for (const auto& product : products) {
        cout << left
             << setw(6) << product.id
             << setw(22) << product.name
             << setw(16) << categoryName(product.category)
             << setw(14) << fixed << setprecision(2)
             << product.price
             << product.stock
             << "\n";
    }

    if (products.empty()) {
        cout << "No matching records.\n";
    }
}

void printGroups(
    const map<Category, GroupStatistics>& groups
) {
    cout << "\nGROUP BY CATEGORY\n";

    for (const auto& [category, statistics] : groups) {
        double averagePrice = statistics.productCount
            ? statistics.totalPrice / statistics.productCount
            : 0;

        cout << "\nCategory: " << categoryName(category)
             << "\nProducts: " << statistics.productCount
             << "\nTotal stock: " << statistics.totalStock
             << "\nAverage price: " << fixed
             << setprecision(2) << averagePrice
             << "\nInventory value: "
             << statistics.totalValue << "\n";
    }
}

int main() {
    try {
        InventoryDatabase database;

        database.insertCategory(Category::Electronics);
        database.insertCategory(Category::Furniture);
        database.insertCategory(Category::Stationery);

        // INSERT
        database.insert(
            "Laptop", Category::Electronics, 65000, 12
        );

        database.insert(
            "Smartphone", Category::Electronics, 35000, 25
        );

        database.insert(
            "Monitor", Category::Electronics, 18000, 8
        );

        database.insert(
            "Office Chair", Category::Furniture, 8500, 15
        );

        database.insert(
            "Office Desk", Category::Furniture, 12000, 7
        );

        database.insert(
            "Notebook", Category::Stationery, 120, 100
        );

        database.insert(
            "Pen", Category::Stationery, 25, 0
        );

        // SELECT
        printProducts("1. SELECT ALL", database.selectAll());

        // WHERE
        Filter filter;
        filter.minimumPrice = 10000;
        filter.minimumStock = 5;

        printProducts(
            "2. WHERE PRICE >= 10000 AND STOCK >= 5",
            database.selectWhere(filter)
        );

        // WHERE with category
        Filter electronics;
        electronics.category = Category::Electronics;

        printProducts(
            "3. WHERE CATEGORY = ELECTRONICS",
            database.selectWhere(electronics)
        );

        // ORDER BY
        printProducts(
            "4. ORDER BY PRICE ASC",
            database.orderByPrice(false)
        );

        printProducts(
            "5. ORDER BY PRICE DESC",
            database.orderByPrice(true)
        );

        // GROUP BY
        printGroups(database.groupByCategory());

        // UPDATE
        database.updateStock(1, 20);
        database.updatePrice(2, 37000);

        printProducts(
            "6. AFTER UPDATE",
            database.selectAll()
        );

        // DELETE
        database.deleteProduct(5);

        cout << "\n7. DELETE OUT OF STOCK\n";
        cout << "Deleted records: "
             << database.deleteOutOfStock() << "\n";

        // Transaction
        cout << "\n8. TRANSACTION ROLLBACK TEST\n";

        try {
            database.transaction([](InventoryDatabase& temporary) {
                temporary.updateStock(1, 50);

                temporary.insert(
                    "Temporary Product",
                    Category::Electronics,
                    1000,
                    5
                );

                throw runtime_error(
                    "Simulated transaction failure."
                );
            });
        } catch (const exception& error) {
            cout << "Transaction failed: "
                 << error.what() << "\n";
        }

        printProducts(
            "9. STATE AFTER ROLLBACK",
            database.selectAll()
        );

        // Successful transaction
        database.transaction([](InventoryDatabase& temporary) {
            temporary.updateStock(1, 30);
            temporary.updateStock(2, 40);
        });

        printProducts(
            "10. STATE AFTER COMMIT",
            database.selectAll()
        );

        // Validation
        cout << "\n11. INVALID INPUT TEST\n";

        try {
            database.insert(
                "Invalid",
                Category::Electronics,
                -100,
                5
            );
        } catch (const exception& error) {
            cout << "Validation error: "
                 << error.what() << "\n";
        }

        cout << "\n12. MISSING RECORD TEST\n";

        try {
            database.deleteProduct(9999);
        } catch (const exception& error) {
            cout << "Database error: "
                 << error.what() << "\n";
        }

        cout << "\nC++17 demonstration completed.\n";
    } catch (const exception& error) {
        cerr << "Application failure: "
             << error.what() << "\n";

        return 1;
    }

    return 0;
}
