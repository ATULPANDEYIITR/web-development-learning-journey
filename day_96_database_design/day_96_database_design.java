import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.stream.Collectors;

/*
 * DATABASE DESIGN AND ENTERPRISE DATA GOVERNANCE
 *
 * Java 17
 *
 * Scenario: Enterprise order management.
 *
 * Architectural components:
 * - Immutable domain records
 * - Relational entities
 * - Referential integrity
 * - Unique and check constraints
 * - Secondary indexes
 * - Transaction boundaries
 * - Optimistic version checking
 * - Domain events
 * - Audit records
 * - Service-layer validation
 *
 * This program is an in-memory domain model, not a JDBC database driver.
 */

public class DatabaseDesign {

    enum OrderStatus {
        PENDING,
        CONFIRMED,
        SHIPPED,
        CANCELLED
    }

    static class DatabaseException extends RuntimeException {
        DatabaseException(String message) {
            super(message);
        }
    }

    static class ConstraintViolation extends DatabaseException {
        ConstraintViolation(String message) {
            super(message);
        }
    }

    static class TransactionException extends DatabaseException {
        TransactionException(String message) {
            super(message);
        }
    }

    record Customer(
        int id,
        String name,
        String email,
        Instant createdAt
    ) {}

    record Category(
        int id,
        String name
    ) {}

    record Product(
        int id,
        int categoryId,
        String name,
        BigDecimal price,
        int stock,
        long version
    ) {
        Product withStock(int newStock) {
            return new Product(
                id, categoryId, name, price, newStock, version + 1
            );
        }
    }

    record Order(
        int id,
        int customerId,
        OrderStatus status,
        Instant createdAt,
        long version
    ) {
        Order withStatus(OrderStatus newStatus) {
            return new Order(
                id,
                customerId,
                newStatus,
                createdAt,
                version + 1
            );
        }
    }

    record OrderItem(
        int orderId,
        int productId,
        int quantity,
        BigDecimal unitPrice
    ) {}

    record OrderLineRequest(
        int productId,
        int quantity
    ) {}

    record AuditEvent(
        UUID id,
        String eventType,
        Instant occurredAt,
        String description
    ) {}

    record OrderReport(
        int orderId,
        String customerName,
        int lineCount,
        BigDecimal total,
        OrderStatus status
    ) {}

    record OrderCreationResult(
        int orderId,
        List<OrderItem> items
    ) {}

    interface DomainValidator<T> {
        void validate(T value);
    }

    static final class CustomerValidator
        implements DomainValidator<Customer> {

        @Override
        public void validate(Customer customer) {
            Objects.requireNonNull(customer);

            if (customer.name() == null ||
                customer.name().isBlank() ||
                customer.name().length() > 100) {
                throw new ConstraintViolation("Invalid customer name");
            }

            if (customer.email() == null ||
                customer.email().length() > 254 ||
                !customer.email().matches(
                    "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
                )) {
                throw new ConstraintViolation("Invalid email");
            }
        }
    }

    static final class ProductValidator
        implements DomainValidator<Product> {

        @Override
        public void validate(Product product) {
            if (product.price() == null ||
                product.price().signum() < 0 ||
                product.stock() < 0 ||
                product.name() == null ||
                product.name().isBlank()) {
                throw new ConstraintViolation("Invalid product");
            }
        }
    }

    /*
     * All mutable tables and indexes are held in one state object.
     * A transaction works on a copy and publishes it only after validation.
     */
    static final class DatabaseState {

        Map<Integer, Customer> customers = new LinkedHashMap<>();
        Map<Integer, Category> categories = new LinkedHashMap<>();
        Map<Integer, Product> products = new LinkedHashMap<>();
        Map<Integer, Order> orders = new LinkedHashMap<>();

        Map<String, OrderItem> orderItems = new LinkedHashMap<>();

        Map<String, Integer> emailIndex = new HashMap<>();
        Map<Integer, Set<Integer>> categoryIndex = new HashMap<>();
        Map<Integer, Set<Integer>> customerOrderIndex = new HashMap<>();

        int customerSequence = 1;
        int categorySequence = 1;
        int productSequence = 1;
        int orderSequence = 1;

        DatabaseState copy() {
            DatabaseState copy = new DatabaseState();

            copy.customers = new LinkedHashMap<>(customers);
            copy.categories = new LinkedHashMap<>(categories);
            copy.products = new LinkedHashMap<>(products);
            copy.orders = new LinkedHashMap<>(orders);
            copy.orderItems = new LinkedHashMap<>(orderItems);

            copy.emailIndex = new HashMap<>(emailIndex);

            categoryIndex.forEach(
                (key, value) ->
                    copy.categoryIndex.put(key, new HashSet<>(value))
            );

            customerOrderIndex.forEach(
                (key, value) ->
                    copy.customerOrderIndex.put(key, new HashSet<>(value))
            );

            copy.customerSequence = customerSequence;
            copy.categorySequence = categorySequence;
            copy.productSequence = productSequence;
            copy.orderSequence = orderSequence;

            return copy;
        }
    }

    static final class DatabaseTransaction {

        private final DatabaseState working;
        private boolean completed;

        DatabaseTransaction(DatabaseState original) {
            working = original.copy();
        }

        DatabaseState state() {
            if (completed) {
                throw new TransactionException("Transaction completed");
            }

            return working;
        }

        void commit(Database owner) {
            if (completed) {
                throw new TransactionException("Already committed");
            }

            owner.validateState(working);
            owner.state = working;
            completed = true;
        }
    }

    static final class Database {

        private DatabaseState state = new DatabaseState();

        private final List<AuditEvent> auditEvents =
            new ArrayList<>();

        private final CustomerValidator customerValidator =
            new CustomerValidator();

        private final ProductValidator productValidator =
            new ProductValidator();

        private boolean transactionActive;

        private static String orderItemKey(int orderId, int productId) {
            return orderId + ":" + productId;
        }

        private void recordEvent(String type, String description) {
            auditEvents.add(
                new AuditEvent(
                    UUID.randomUUID(),
                    type,
                    Instant.now(),
                    description
                )
            );
        }

        synchronized int addCustomer(String name, String email) {
            Customer customer = new Customer(
                state.customerSequence,
                name == null ? null : name.trim(),
                email == null ? null : email.trim().toLowerCase(),
                Instant.now()
            );

            customerValidator.validate(customer);

            if (state.emailIndex.containsKey(customer.email())) {
                throw new ConstraintViolation("Duplicate email");
            }

            int id = state.customerSequence++;

            customer = new Customer(
                id,
                customer.name(),
                customer.email(),
                customer.createdAt()
            );

            state.customers.put(id, customer);
            state.emailIndex.put(customer.email(), id);

            recordEvent("CUSTOMER_CREATED", "Customer " + id);

            return id;
        }

        synchronized int addCategory(String name) {
            if (name == null || name.isBlank()) {
                throw new ConstraintViolation("Invalid category");
            }

            boolean duplicate = state.categories.values()
                .stream()
                .anyMatch(c -> c.name().equalsIgnoreCase(name.trim()));

            if (duplicate) {
                throw new ConstraintViolation("Duplicate category");
            }

            int id = state.categorySequence++;

            state.categories.put(
                id,
                new Category(id, name.trim())
            );

            return id;
        }

        synchronized int addProduct(
            int categoryId,
            String name,
            BigDecimal price,
            int stock
        ) {
            if (!state.categories.containsKey(categoryId)) {
                throw new ConstraintViolation(
                    "Category foreign key violation"
                );
            }

            Product product = new Product(
                state.productSequence,
                categoryId,
                name == null ? null : name.trim(),
                price,
                stock,
                0
            );

            productValidator.validate(product);

            int id = state.productSequence++;

            state.products.put(
                id,
                new Product(
                    id,
                    categoryId,
                    product.name(),
                    product.price().setScale(2, RoundingMode.UNNECESSARY),
                    stock,
                    0
                )
            );

            state.categoryIndex
                .computeIfAbsent(categoryId, key -> new HashSet<>())
                .add(id);

            return id;
        }

        synchronized int createOrder(
            int customerId,
            List<OrderLineRequest> requests
        ) {
            if (transactionActive) {
                throw new TransactionException(
                    "Concurrent transaction on this service is not supported"
                );
            }

            if (requests == null || requests.isEmpty()) {
                throw new ConstraintViolation("Empty order");
            }

            Set<Integer> uniqueProducts = new HashSet<>();

            for (OrderLineRequest request : requests) {
                if (request.quantity() <= 0) {
                    throw new ConstraintViolation("Quantity must be positive");
                }

                if (!uniqueProducts.add(request.productId())) {
                    throw new ConstraintViolation("Duplicate product");
                }
            }

            if (!state.customers.containsKey(customerId)) {
                throw new ConstraintViolation("Customer does not exist");
            }

            transactionActive = true;

            try {
                DatabaseTransaction transaction =
                    new DatabaseTransaction(state);

                DatabaseState working = transaction.state();

                int orderId = working.orderSequence++;

                Order order = new Order(
                    orderId,
                    customerId,
                    OrderStatus.PENDING,
                    Instant.now(),
                    0
                );

                working.orders.put(orderId, order);

                working.customerOrderIndex
                    .computeIfAbsent(customerId, key -> new HashSet<>())
                    .add(orderId);

                for (OrderLineRequest request : requests) {
                    Product product =
                        working.products.get(request.productId());

                    if (product == null) {
                        throw new ConstraintViolation(
                            "Product does not exist"
                        );
                    }

                    if (product.stock() < request.quantity()) {
                        throw new ConstraintViolation(
                            "Insufficient stock"
                        );
                    }

                    OrderItem item = new OrderItem(
                        orderId,
                        product.id(),
                        request.quantity(),
                        product.price()
                    );

                    working.orderItems.put(
                        orderItemKey(orderId, product.id()),
                        item
                    );

                    working.products.put(
                        product.id(),
                        product.withStock(
                            product.stock() - request.quantity()
                        )
                    );
                }

                transaction.commit(this);

                recordEvent(
                    "ORDER_CREATED",
                    "Order " + orderId
                );

                return orderId;

            } catch (RuntimeException exception) {
                recordEvent(
                    "ORDER_ROLLED_BACK",
                    exception.getMessage()
                );

                throw exception;
            } finally {
                transactionActive = false;
            }
        }

        synchronized void changeOrderStatus(
            int orderId,
            OrderStatus newStatus,
            long expectedVersion
        ) {
            Order current = state.orders.get(orderId);

            if (current == null) {
                throw new ConstraintViolation("Order not found");
            }

            if (current.version() != expectedVersion) {
                throw new TransactionException("Stale order version");
            }

            boolean valid = switch (current.status()) {
                case PENDING ->
                    newStatus == OrderStatus.CONFIRMED ||
                    newStatus == OrderStatus.CANCELLED;

                case CONFIRMED ->
                    newStatus == OrderStatus.SHIPPED ||
                    newStatus == OrderStatus.CANCELLED;

                case SHIPPED, CANCELLED -> false;
            };

            if (!valid) {
                throw new ConstraintViolation("Invalid status transition");
            }

            DatabaseTransaction transaction =
                new DatabaseTransaction(state);

            DatabaseState working = transaction.state();

            if (newStatus == OrderStatus.CANCELLED) {
                List<OrderItem> items = working.orderItems.values()
                    .stream()
                    .filter(item -> item.orderId() == orderId)
                    .toList();

                for (OrderItem item : items) {
                    Product product =
                        working.products.get(item.productId());

                    working.products.put(
                        product.id(),
                        product.withStock(
                            product.stock() + item.quantity()
                        )
                    );
                }
            }

            working.orders.put(
                orderId,
                current.withStatus(newStatus)
            );

            transaction.commit(this);

            recordEvent(
                "ORDER_STATUS_CHANGED",
                orderId + " -> " + newStatus
            );
        }

        Optional<OrderReport> orderReport(int orderId) {
            Order order = state.orders.get(orderId);

            if (order == null) {
                return Optional.empty();
            }

            Customer customer =
                state.customers.get(order.customerId());

            List<OrderItem> items = state.orderItems.values()
                .stream()
                .filter(item -> item.orderId() == orderId)
                .toList();

            BigDecimal total = items.stream()
                .map(item -> item.unitPrice().multiply(
                    BigDecimal.valueOf(item.quantity())
                ))
                .reduce(BigDecimal.ZERO, BigDecimal::add);

            return Optional.of(
                new OrderReport(
                    orderId,
                    customer.name(),
                    items.size(),
                    total,
                    order.status()
                )
            );
        }

        List<Product> productsByCategory(int categoryId) {
            Set<Integer> ids = state.categoryIndex.getOrDefault(
                categoryId,
                Collections.emptySet()
            );

            return ids.stream()
                .map(state.products::get)
                .filter(Objects::nonNull)
                .sorted(Comparator.comparing(Product::name))
                .toList();
        }

        List<OrderReport> customerReports() {
            return state.customers.values()
                .stream()
                .map(customer ->
                    state.customerOrderIndex.getOrDefault(
                        customer.id(),
                        Collections.emptySet()
                    ).stream()
                    .map(this::orderReport)
                    .flatMap(Optional::stream)
                    .toList()
                )
                .flatMap(List::stream)
                .toList();
        }

        void validateState(DatabaseState candidate) {
            for (Product product : candidate.products.values()) {
                if (!candidate.categories.containsKey(product.categoryId())) {
                    throw new ConstraintViolation("Broken product FK");
                }

                productValidator.validate(product);
            }

            for (Order order : candidate.orders.values()) {
                if (!candidate.customers.containsKey(order.customerId())) {
                    throw new ConstraintViolation("Broken order FK");
                }
            }

            for (OrderItem item : candidate.orderItems.values()) {
                if (!candidate.orders.containsKey(item.orderId()) ||
                    !candidate.products.containsKey(item.productId())) {
                    throw new ConstraintViolation("Broken order item FK");
                }
            }
        }

        boolean integrityCheck() {
            try {
                validateState(state);

                return state.customers.values()
                    .stream()
                    .allMatch(customer ->
                        Objects.equals(
                            state.emailIndex.get(customer.email()),
                            customer.id()
                        )
                    );
            } catch (DatabaseException exception) {
                return false;
            }
        }

        int stockOf(int productId) {
            Product product = state.products.get(productId);

            if (product == null) {
                throw new ConstraintViolation("Product not found");
            }

            return product.stock();
        }

        List<AuditEvent> auditEvents() {
            return List.copyOf(auditEvents);
        }
    }

    public static void main(String[] args) {

        Database database = new Database();

        int customerId = database.addCustomer(
            "Atul Pandey",
            "atul@example.com"
        );

        int categoryId = database.addCategory("Electronics");

        int laptopId = database.addProduct(
            categoryId,
            "Business Laptop",
            new BigDecimal("65000.00"),
            10
        );

        int mouseId = database.addProduct(
            categoryId,
            "Wireless Mouse",
            new BigDecimal("1200.00"),
            20
        );

        int orderId = database.createOrder(
            customerId,
            List.of(
                new OrderLineRequest(laptopId, 1),
                new OrderLineRequest(mouseId, 2)
            )
        );

        System.out.println("ORDER REPORT");

        database.orderReport(orderId).ifPresent(report -> {
            System.out.println(report);
        });

        database.changeOrderStatus(
            orderId,
            OrderStatus.CONFIRMED,
            0
        );

        System.out.println("\nCATEGORY PRODUCTS");

        database.productsByCategory(categoryId)
            .forEach(System.out::println);

        System.out.println("\nCUSTOMER REPORTS");

        database.customerReports()
            .forEach(System.out::println);

        int originalStock = database.stockOf(laptopId);

        try {
            database.createOrder(
                customerId,
                List.of(new OrderLineRequest(laptopId, 500))
            );
        } catch (DatabaseException exception) {
            System.out.println(
                "\nEXPECTED TRANSACTION FAILURE: " +
                exception.getMessage()
            );
        }

        if (database.stockOf(laptopId) != originalStock) {
            throw new IllegalStateException(
                "Transaction rollback failed"
            );
        }

        try {
            database.changeOrderStatus(
                orderId,
                OrderStatus.PENDING,
                1
            );
        } catch (DatabaseException exception) {
            System.out.println(
                "EXPECTED STATE FAILURE: " +
                exception.getMessage()
            );
        }

        System.out.println(
            "\nINTEGRITY CHECK: " + database.integrityCheck()
        );

        System.out.println(
            "AUDIT EVENTS: " + database.auditEvents().size()
        );

        System.out.println(
            "FINAL LAPTOP STOCK: " + database.stockOf(laptopId)
        );
    }
}
