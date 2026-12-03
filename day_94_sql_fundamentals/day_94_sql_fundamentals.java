import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.EnumMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * SQL FUNDAMENTALS
 * Java 17 enterprise inventory management example.
 *
 * Demonstrates:
 * SELECT, INSERT, UPDATE, DELETE, WHERE, ORDER BY, GROUP BY.
 *
 * Run:
 * javac SqlFundamentals.java
 * java SqlFundamentals
 */

public class SqlFundamentals {

    enum Category {
        ELECTRONICS,
        FURNITURE,
        STATIONERY
    }

    record Product(
        int id,
        String name,
        Category category,
        BigDecimal price,
        int stock,
        Instant createdAt
    ) {
        Product {
            Objects.requireNonNull(name, "Name is required.");
            Objects.requireNonNull(category, "Category is required.");
            Objects.requireNonNull(price, "Price is required.");
            Objects.requireNonNull(createdAt, "Creation time is required.");

            if (name.isBlank()) {
                throw new ValidationException("Product name cannot be blank.");
            }

            if (price.signum() < 0) {
                throw new ValidationException("Price cannot be negative.");
            }

            if (stock < 0) {
                throw new ValidationException("Stock cannot be negative.");
            }

            price = price.setScale(2, RoundingMode.HALF_UP);
        }
    }

    record ProductFilter(
        Optional<Category> category,
        Optional<BigDecimal> minimumPrice,
        Optional<BigDecimal> maximumPrice,
        Optional<Integer> minimumStock
    ) {
        ProductFilter {
            Objects.requireNonNull(category);
            Objects.requireNonNull(minimumPrice);
            Objects.requireNonNull(maximumPrice);
            Objects.requireNonNull(minimumStock);

            if (minimumPrice.isPresent()
                    && minimumPrice.get().signum() < 0) {
                throw new ValidationException("Invalid minimum price.");
            }

            if (maximumPrice.isPresent()
                    && maximumPrice.get().signum() < 0) {
                throw new ValidationException("Invalid maximum price.");
            }

            if (minimumPrice.isPresent()
                    && maximumPrice.isPresent()
                    && minimumPrice.get().compareTo(
                        maximumPrice.get()
                    ) > 0) {
                throw new ValidationException("Invalid price range.");
            }

            if (minimumStock.isPresent()
                    && minimumStock.get() < 0) {
                throw new ValidationException("Invalid stock filter.");
            }
        }

        boolean matches(Product product) {
            return category.map(
                        value -> product.category() == value
                    ).orElse(true)
                && minimumPrice.map(
                        value -> product.price().compareTo(value) >= 0
                    ).orElse(true)
                && maximumPrice.map(
                        value -> product.price().compareTo(value) <= 0
                    ).orElse(true)
                && minimumStock.map(
                        value -> product.stock() >= value
                    ).orElse(true);
        }
    }

    record CategoryReport(
        Category category,
        long productCount,
        long totalStock,
        BigDecimal averagePrice,
        BigDecimal inventoryValue
    ) {}

    static class ValidationException extends RuntimeException {
        ValidationException(String message) {
            super(message);
        }
    }

    static class DatabaseException extends RuntimeException {
        DatabaseException(String message) {
            super(message);
        }
    }

    /*
     * In-memory repository.
     * LinkedHashMap preserves deterministic insertion order.
     */
    static class ProductRepository {

        private Map<Integer, Product> products =
            new LinkedHashMap<>();

        private int nextId = 1;

        // INSERT
        public synchronized Product insert(
            String name,
            Category category,
            BigDecimal price,
            int stock
        ) {
            Product product = new Product(
                nextId,
                name,
                category,
                price,
                stock,
                Instant.now()
            );

            products.put(nextId, product);
            nextId++;

            return product;
        }

        // SELECT
        public synchronized List<Product> findAll() {
            return List.copyOf(products.values());
        }

        public synchronized Optional<Product> findById(int id) {
            return Optional.ofNullable(products.get(id));
        }

        // WHERE
        public synchronized List<Product> findByFilter(
            ProductFilter filter
        ) {
            return products.values()
                .stream()
                .filter(filter::matches)
                .toList();
        }

        // SELECT with predicate
        public synchronized List<Product> findByPredicate(
            Predicate<Product> predicate
        ) {
            return products.values()
                .stream()
                .filter(predicate)
                .toList();
        }

        // ORDER BY
        public synchronized List<Product> orderByPrice(
            boolean descending
        ) {
            Comparator<Product> comparator =
                Comparator.comparing(Product::price)
                    .thenComparing(Product::id);

            if (descending) {
                comparator = comparator
                    .reversed();
            }

            return products.values()
                .stream()
                .sorted(comparator)
                .toList();
        }

        // GROUP BY
        public synchronized List<CategoryReport> groupByCategory() {
            Map<Category, List<Product>> groups =
                products.values()
                    .stream()
                    .collect(Collectors.groupingBy(
                        Product::category,
                        () -> new EnumMap<>(Category.class),
                        Collectors.toList()
                    ));

            List<CategoryReport> reports = new ArrayList<>();

            for (Category category : Category.values()) {
                List<Product> group = groups.getOrDefault(
                    category,
                    List.of()
                );

                long totalStock = group.stream()
                    .mapToLong(Product::stock)
                    .sum();

                BigDecimal totalPrice = group.stream()
                    .map(Product::price)
                    .reduce(BigDecimal.ZERO, BigDecimal::add);

                BigDecimal averagePrice = group.isEmpty()
                    ? BigDecimal.ZERO
                    : totalPrice.divide(
                        BigDecimal.valueOf(group.size()),
                        2,
                        RoundingMode.HALF_UP
                    );

                BigDecimal inventoryValue = group.stream()
                    .map(product -> product.price()
                        .multiply(BigDecimal.valueOf(product.stock())))
                    .reduce(BigDecimal.ZERO, BigDecimal::add);

                reports.add(new CategoryReport(
                    category,
                    group.size(),
                    totalStock,
                    averagePrice,
                    inventoryValue
                ));
            }

            return List.copyOf(reports);
        }

        // UPDATE
        public synchronized Product updateStock(
            int id,
            int newStock
        ) {
            Product existing = requireProduct(id);

            Product updated = new Product(
                existing.id(),
                existing.name(),
                existing.category(),
                existing.price(),
                newStock,
                existing.createdAt()
            );

            products.put(id, updated);

            return updated;
        }

        public synchronized Product updatePrice(
            int id,
            BigDecimal newPrice
        ) {
            Product existing = requireProduct(id);

            Product updated = new Product(
                existing.id(),
                existing.name(),
                existing.category(),
                newPrice,
                existing.stock(),
                existing.createdAt()
            );

            products.put(id, updated);

            return updated;
        }

        // DELETE
        public synchronized Product delete(int id) {
            Product removed = products.remove(id);

            if (removed == null) {
                throw new DatabaseException(
                    "Product " + id + " does not exist."
                );
            }

            return removed;
        }

        public synchronized int deleteOutOfStock() {
            int previousSize = products.size();

            products.entrySet().removeIf(
                entry -> entry.getValue().stock() == 0
            );

            return previousSize - products.size();
        }

        private Product requireProduct(int id) {
            Product product = products.get(id);

            if (product == null) {
                throw new DatabaseException(
                    "Product " + id + " does not exist."
                );
            }

            return product;
        }

        /*
         * Transaction uses copy-on-write.
         * A failed operation does not replace the original repository state.
         */
        public synchronized void transaction(
            java.util.function.Consumer<ProductRepository> operation
        ) {
            ProductRepository temporary = new ProductRepository();

            temporary.products = new LinkedHashMap<>(products);
            temporary.nextId = nextId;

            operation.accept(temporary);

            products = temporary.products;
            nextId = temporary.nextId;
        }
    }

    private static BigDecimal money(String value) {
        return new BigDecimal(value);
    }

    private static void printProducts(
        String title,
        List<Product> products
    ) {
        System.out.println("\n" + title);

        System.out.printf(
            "%-5s %-20s %-15s %-12s %-8s%n",
            "ID", "PRODUCT", "CATEGORY", "PRICE", "STOCK"
        );

        System.out.println("-".repeat(68));

        for (Product product : products) {
            System.out.printf(
                "%-5d %-20s %-15s %-12s %-8d%n",
                product.id(),
                product.name(),
                product.category(),
                product.price(),
                product.stock()
            );
        }

        if (products.isEmpty()) {
            System.out.println("No matching records.");
        }
    }

    private static void printReports(
        List<CategoryReport> reports
    ) {
        System.out.println("\nGROUP BY CATEGORY");

        for (CategoryReport report : reports) {
            System.out.println(
                "\nCategory: " + report.category()
                + "\nProduct count: " + report.productCount()
                + "\nTotal stock: " + report.totalStock()
                + "\nAverage price: " + report.averagePrice()
                + "\nInventory value: " + report.inventoryValue()
            );
        }
    }

    public static void main(String[] args) {

        ProductRepository repository = new ProductRepository();

        try {
            // INSERT
            repository.insert(
                "Laptop", Category.ELECTRONICS,
                money("65000"), 12
            );

            repository.insert(
                "Smartphone", Category.ELECTRONICS,
                money("35000"), 25
            );

            repository.insert(
                "Monitor", Category.ELECTRONICS,
                money("18000"), 8
            );

            repository.insert(
                "Office Chair", Category.FURNITURE,
                money("8500"), 15
            );

            repository.insert(
                "Office Desk", Category.FURNITURE,
                money("12000"), 7
            );

            repository.insert(
                "Notebook", Category.STATIONERY,
                money("120"), 100
            );

            repository.insert(
                "Pen", Category.STATIONERY,
                money("25"), 0
            );

            // SELECT
            printProducts(
                "1. SELECT ALL",
                repository.findAll()
            );

            // WHERE
            ProductFilter filter = new ProductFilter(
                Optional.empty(),
                Optional.of(money("10000")),
                Optional.of(money("70000")),
                Optional.of(5)
            );

            printProducts(
                "2. WHERE PRICE BETWEEN 10000 AND 70000 AND STOCK >= 5",
                repository.findByFilter(filter)
            );

            // WHERE by category
            ProductFilter electronicsFilter = new ProductFilter(
                Optional.of(Category.ELECTRONICS),
                Optional.empty(),
                Optional.empty(),
                Optional.empty()
            );

            printProducts(
                "3. WHERE CATEGORY = ELECTRONICS",
                repository.findByFilter(electronicsFilter)
            );

            // ORDER BY
            printProducts(
                "4. ORDER BY PRICE ASC",
                repository.orderByPrice(false)
            );

            printProducts(
                "5. ORDER BY PRICE DESC",
                repository.orderByPrice(true)
            );

            // GROUP BY
            printReports(repository.groupByCategory());

            // UPDATE
            repository.updateStock(1, 20);
            repository.updatePrice(2, money("37000"));

            printProducts(
                "6. AFTER UPDATE",
                repository.findAll()
            );

            // DELETE
            repository.delete(5);

            System.out.println(
                "\n7. ZERO-STOCK DELETION: "
                + repository.deleteOutOfStock()
            );

            // Failed transaction
            System.out.println("\n8. TRANSACTION ROLLBACK");

            try {
                repository.transaction(temporary -> {
                    temporary.updateStock(1, 100);

                    temporary.insert(
                        "Temporary Product",
                        Category.ELECTRONICS,
                        money("500"),
                        5
                    );

                    throw new DatabaseException(
                        "Simulated transaction failure."
                    );
                });
            } catch (DatabaseException error) {
                System.out.println(error.getMessage());
            }

            printProducts(
                "9. DATABASE AFTER ROLLBACK",
                repository.findAll()
            );

            // Successful transaction
            repository.transaction(temporary -> {
                temporary.updateStock(1, 30);
                temporary.updateStock(2, 40);
            });

            printProducts(
                "10. DATABASE AFTER COMMIT",
                repository.findAll()
            );

            // Validation failure
            System.out.println("\n11. VALIDATION");

            try {
                repository.insert(
                    "Invalid Product",
                    Category.ELECTRONICS,
                    money("-100"),
                    5
                );
            } catch (ValidationException error) {
                System.out.println(error.getMessage());
            }

            // Missing record
            System.out.println("\n12. MISSING RECORD");

            try {
                repository.delete(9999);
            } catch (DatabaseException error) {
                System.out.println(error.getMessage());
            }

            System.out.println("\nJava 17 demonstration completed.");

        } catch (RuntimeException error) {
            System.err.println(
                "Application failure: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}
