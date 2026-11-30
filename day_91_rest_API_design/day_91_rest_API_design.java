import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * REST API Enterprise Resource Management
 *
 * Java version: 17
 * Dependencies: Java standard library.
 *
 * Compile:
 * javac Main.java
 *
 * Run:
 * java Main
 */

public class Main {

    // -----------------------------------------------------
    // HTTP Domain Types
    // -----------------------------------------------------

    enum HttpMethod {
        GET,
        POST,
        PUT,
        PATCH,
        DELETE
    }

    enum HttpStatus {

        OK(200),
        CREATED(201),
        NO_CONTENT(204),
        BAD_REQUEST(400),
        UNAUTHORIZED(401),
        FORBIDDEN(403),
        NOT_FOUND(404),
        METHOD_NOT_ALLOWED(405),
        CONFLICT(409),
        UNPROCESSABLE_ENTITY(422),
        INTERNAL_SERVER_ERROR(500);

        private final int code;

        HttpStatus(int code) {
            this.code = code;
        }

        public int code() {
            return code;
        }
    }

    enum ResourceState {
        ACTIVE,
        DELETED
    }

    enum SortDirection {
        ASCENDING,
        DESCENDING
    }

    enum SortField {
        NAME,
        CATEGORY,
        PRICE,
        STOCK,
        CREATED_AT
    }


    // -----------------------------------------------------
    // Custom Exceptions
    // -----------------------------------------------------

    static class ApiException extends RuntimeException {

        private final HttpStatus status;

        ApiException(HttpStatus status, String message) {
            super(message);
            this.status = status;
        }

        public HttpStatus getStatus() {
            return status;
        }
    }


    // -----------------------------------------------------
    // Immutable Domain Model
    // -----------------------------------------------------

    record Product(
        UUID id,
        String name,
        String category,
        double price,
        int stock,
        Instant createdAt,
        Instant updatedAt,
        long version,
        ResourceState state
    ) {

        Product {

            Objects.requireNonNull(id);
            Objects.requireNonNull(name);
            Objects.requireNonNull(category);
            Objects.requireNonNull(createdAt);
            Objects.requireNonNull(updatedAt);
            Objects.requireNonNull(state);

            if (name.isBlank() || category.isBlank()) {
                throw new IllegalArgumentException(
                    "Product name and category cannot be empty"
                );
            }

            if (!Double.isFinite(price) || price < 0) {
                throw new IllegalArgumentException("Invalid price");
            }

            if (stock < 0 || version < 1) {
                throw new IllegalArgumentException(
                    "Invalid stock or version"
                );
            }
        }

        Product update(
            ProductInput input,
            boolean replace
        ) {

            String newName = input.name()
                .orElse(replace ? null : name);

            String newCategory = input.category()
                .orElse(replace ? null : category);

            double newPrice = input.price()
                .orElse(replace ? Double.NaN : price);

            int newStock = input.stock()
                .orElse(replace ? -1 : stock);

            if (
                newName == null ||
                newCategory == null ||
                !Double.isFinite(newPrice) ||
                newStock < 0
            ) {
                throw new ApiException(
                    HttpStatus.BAD_REQUEST,
                    "PUT requires every resource field"
                );
            }

            return new Product(
                id,
                newName,
                newCategory,
                newPrice,
                newStock,
                createdAt,
                Instant.now(),
                version + 1,
                state
            );
        }

        Product markDeleted() {

            return new Product(
                id,
                name,
                category,
                price,
                stock,
                createdAt,
                Instant.now(),
                version + 1,
                ResourceState.DELETED
            );
        }
    }


    record ProductInput(
        Optional<String> name,
        Optional<String> category,
        Optional<Double> price,
        Optional<Integer> stock
    ) {

        ProductInput {
            Objects.requireNonNull(name);
            Objects.requireNonNull(category);
            Objects.requireNonNull(price);
            Objects.requireNonNull(stock);
        }
    }


    record ProductFilter(
        Optional<String> category,
        Optional<String> search,
        Optional<Double> minimumPrice,
        Optional<Double> maximumPrice
    ) {

        ProductFilter {
            Objects.requireNonNull(category);
            Objects.requireNonNull(search);
            Objects.requireNonNull(minimumPrice);
            Objects.requireNonNull(maximumPrice);
        }
    }


    record PageRequest(
        int page,
        int pageSize,
        SortField sortField,
        SortDirection direction
    ) {

        PageRequest {

            if (page < 1 || pageSize < 1 || pageSize > 100) {
                throw new ApiException(
                    HttpStatus.BAD_REQUEST,
                    "Invalid pagination parameters"
                );
            }

            Objects.requireNonNull(sortField);
            Objects.requireNonNull(direction);
        }
    }


    record PageResponse<T>(
        List<T> items,
        int page,
        int pageSize,
        long totalItems,
        long totalPages
    ) {

        PageResponse {
            items = List.copyOf(items);
        }
    }


    record ApiResponse<T>(
        HttpStatus status,
        Optional<T> data,
        String message
    ) {}


    // -----------------------------------------------------
    // Input Validation
    // -----------------------------------------------------

    static class ProductValidator {

        static void validateText(
            Optional<String> value,
            String field
        ) {

            value.ifPresent(text -> {

                if (
                    text.isBlank() ||
                    text.length() > 120
                ) {
                    throw new ApiException(
                        HttpStatus.UNPROCESSABLE_ENTITY,
                        field + " must contain 1 to 120 characters"
                    );
                }
            });
        }

        static void validatePrice(Optional<Double> value) {

            value.ifPresent(price -> {

                if (
                    !Double.isFinite(price) ||
                    price < 0 ||
                    price > 1_000_000_000
                ) {
                    throw new ApiException(
                        HttpStatus.UNPROCESSABLE_ENTITY,
                        "Price is outside the permitted range"
                    );
                }
            });
        }

        static void validateStock(Optional<Integer> value) {

            value.ifPresent(stock -> {

                if (stock < 0 || stock > 1_000_000) {
                    throw new ApiException(
                        HttpStatus.UNPROCESSABLE_ENTITY,
                        "Invalid stock quantity"
                    );
                }
            });
        }

        static void validateCreate(ProductInput input) {

            if (
                input.name().isEmpty() ||
                input.category().isEmpty() ||
                input.price().isEmpty() ||
                input.stock().isEmpty()
            ) {
                throw new ApiException(
                    HttpStatus.BAD_REQUEST,
                    "All fields are required for creation"
                );
            }

            validatePatch(input);
        }

        static void validatePatch(ProductInput input) {

            if (
                input.name().isEmpty() &&
                input.category().isEmpty() &&
                input.price().isEmpty() &&
                input.stock().isEmpty()
            ) {
                throw new ApiException(
                    HttpStatus.BAD_REQUEST,
                    "At least one update field is required"
                );
            }

            validateText(input.name(), "name");
            validateText(input.category(), "category");
            validatePrice(input.price());
            validateStock(input.stock());
        }
    }


    // -----------------------------------------------------
    // Repository Interface
    // -----------------------------------------------------

    interface ProductStore {

        Product save(Product product);

        Optional<Product> findById(UUID id);

        List<Product> findAll();

        void delete(UUID id);
    }


    // -----------------------------------------------------
    // In-Memory Enterprise Repository
    // -----------------------------------------------------

    static class InMemoryProductStore implements ProductStore {

        private final Map<UUID, Product> products = new HashMap<>();

        @Override
        public synchronized Product save(Product product) {

            products.put(product.id(), product);

            return product;
        }

        @Override
        public synchronized Optional<Product> findById(UUID id) {

            return Optional.ofNullable(products.get(id));
        }

        @Override
        public synchronized List<Product> findAll() {

            return List.copyOf(products.values());
        }

        @Override
        public synchronized void delete(UUID id) {

            products.remove(id);
        }
    }


    // -----------------------------------------------------
    // Policy-Based Sorting
    // -----------------------------------------------------

    static class ProductSortPolicy {

        static Comparator<Product> comparator(PageRequest request) {

            Comparator<Product> comparator = switch (
                request.sortField()
            ) {

                case NAME ->
                    Comparator.comparing(Product::name,
                        String.CASE_INSENSITIVE_ORDER);

                case CATEGORY ->
                    Comparator.comparing(Product::category,
                        String.CASE_INSENSITIVE_ORDER);

                case PRICE ->
                    Comparator.comparingDouble(Product::price);

                case STOCK ->
                    Comparator.comparingInt(Product::stock);

                case CREATED_AT ->
                    Comparator.comparing(Product::createdAt);
            };

            if (request.direction() == SortDirection.DESCENDING) {
                comparator = comparator.reversed();
            }

            // A unique identifier provides deterministic tie-breaking.
            return comparator.thenComparing(Product::id);
        }
    }


    // -----------------------------------------------------
    // Service Layer
    // -----------------------------------------------------

    static class ProductService {

        private final ProductStore store;

        ProductService(ProductStore store) {
            this.store = store;
        }

        Product create(ProductInput input) {

            ProductValidator.validateCreate(input);

            Instant now = Instant.now();

            Product product = new Product(
                UUID.randomUUID(),
                input.name().orElseThrow(),
                input.category().orElseThrow(),
                input.price().orElseThrow(),
                input.stock().orElseThrow(),
                now,
                now,
                1,
                ResourceState.ACTIVE
            );

            return store.save(product);
        }

        Product retrieve(UUID id) {

            return store.findById(id)
                .filter(p -> p.state() == ResourceState.ACTIVE)
                .orElseThrow(() -> new ApiException(
                    HttpStatus.NOT_FOUND,
                    "Product not found"
                ));
        }

        Product replace(
            UUID id,
            ProductInput input,
            Optional<Long> expectedVersion
        ) {

            ProductValidator.validateCreate(input);

            return update(id, input, expectedVersion, true);
        }

        Product patch(
            UUID id,
            ProductInput input,
            Optional<Long> expectedVersion
        ) {

            ProductValidator.validatePatch(input);

            return update(id, input, expectedVersion, false);
        }

        private synchronized Product update(
            UUID id,
            ProductInput input,
            Optional<Long> expectedVersion,
            boolean replace
        ) {

            Product existing = retrieve(id);

            // Optimistic concurrency prevents lost updates.
            if (
                expectedVersion.isPresent() &&
                expectedVersion.get() != existing.version()
            ) {
                throw new ApiException(
                    HttpStatus.CONFLICT,
                    "Resource version conflict"
                );
            }

            Product updated = existing.update(input, replace);

            return store.save(updated);
        }

        synchronized void delete(
            UUID id,
            Optional<Long> expectedVersion
        ) {

            Product existing = retrieve(id);

            if (
                expectedVersion.isPresent() &&
                expectedVersion.get() != existing.version()
            ) {
                throw new ApiException(
                    HttpStatus.CONFLICT,
                    "Resource version conflict"
                );
            }

            store.save(existing.markDeleted());
        }

        PageResponse<Product> list(
            ProductFilter filter,
            PageRequest pageRequest
        ) {

            if (
                filter.minimumPrice().isPresent() &&
                filter.maximumPrice().isPresent() &&
                filter.minimumPrice().get() >
                    filter.maximumPrice().get()
            ) {
                throw new ApiException(
                    HttpStatus.BAD_REQUEST,
                    "Minimum price exceeds maximum price"
                );
            }

            Predicate<Product> predicate = product -> {

                if (product.state() != ResourceState.ACTIVE) {
                    return false;
                }

                if (
                    filter.category().isPresent() &&
                    !product.category().equalsIgnoreCase(
                        filter.category().get()
                    )
                ) {
                    return false;
                }

                if (filter.search().isPresent()) {

                    String term = filter.search().get()
                        .toLowerCase();

                    boolean matches =
                        product.name().toLowerCase().contains(term) ||
                        product.category().toLowerCase().contains(term);

                    if (!matches) {
                        return false;
                    }
                }

                if (
                    filter.minimumPrice().isPresent() &&
                    product.price() < filter.minimumPrice().get()
                ) {
                    return false;
                }

                if (
                    filter.maximumPrice().isPresent() &&
                    product.price() > filter.maximumPrice().get()
                ) {
                    return false;
                }

                return true;
            };

            List<Product> filtered = store.findAll()
                .stream()
                .filter(predicate)
                .sorted(ProductSortPolicy.comparator(pageRequest))
                .collect(Collectors.toCollection(ArrayList::new));

            long total = filtered.size();

            long totalPages =
                (total + pageRequest.pageSize() - 1)
                / pageRequest.pageSize();

            long offset =
                (long) (pageRequest.page() - 1)
                * pageRequest.pageSize();

            List<Product> items;

            if (offset >= total) {
                items = List.of();
            } else {

                int start = Math.toIntExact(offset);

                int end = Math.min(
                    start + pageRequest.pageSize(),
                    filtered.size()
                );

                items = filtered.subList(start, end);
            }

            return new PageResponse<>(
                items,
                pageRequest.page(),
                pageRequest.pageSize(),
                total,
                totalPages
            );
        }
    }


    // -----------------------------------------------------
    // Controller Layer
    // -----------------------------------------------------

    static class ProductController {

        private final ProductService service;

        ProductController(ProductService service) {
            this.service = service;
        }

        ApiResponse<Product> create(ProductInput input) {

            Product product = service.create(input);

            return new ApiResponse<>(
                HttpStatus.CREATED,
                Optional.of(product),
                "Product created"
            );
        }

        ApiResponse<Product> get(UUID id) {

            Product product = service.retrieve(id);

            return new ApiResponse<>(
                HttpStatus.OK,
                Optional.of(product),
                "Product retrieved"
            );
        }

        ApiResponse<Product> put(
            UUID id,
            ProductInput input,
            Optional<Long> version
        ) {

            Product product = service.replace(id, input, version);

            return new ApiResponse<>(
                HttpStatus.OK,
                Optional.of(product),
                "Product replaced"
            );
        }

        ApiResponse<Product> patch(
            UUID id,
            ProductInput input,
            Optional<Long> version
        ) {

            Product product = service.patch(id, input, version);

            return new ApiResponse<>(
                HttpStatus.OK,
                Optional.of(product),
                "Product updated"
            );
        }

        ApiResponse<Void> delete(
            UUID id,
            Optional<Long> version
        ) {

            service.delete(id, version);

            return new ApiResponse<>(
                HttpStatus.NO_CONTENT,
                Optional.empty(),
                "Product deleted"
            );
        }

        PageResponse<Product> list(
            ProductFilter filter,
            PageRequest pageRequest
        ) {

            return service.list(filter, pageRequest);
        }
    }


    // -----------------------------------------------------
    // Demonstration
    // -----------------------------------------------------

    static Optional<String> text(String value) {
        return Optional.ofNullable(value);
    }

    static Optional<Double> number(Double value) {
        return Optional.ofNullable(value);
    }

    static Optional<Integer> integer(Integer value) {
        return Optional.ofNullable(value);
    }

    static ProductInput fullInput(
        String name,
        String category,
        double price,
        int stock
    ) {

        return new ProductInput(
            text(name),
            text(category),
            number(price),
            integer(stock)
        );
    }

    static ProductInput partialInput(
        Optional<String> name,
        Optional<String> category,
        Optional<Double> price,
        Optional<Integer> stock
    ) {

        return new ProductInput(
            name,
            category,
            price,
            stock
        );
    }

    static void printProduct(Product product) {

        System.out.printf(
            "%s | %s | %s | %.2f | Stock: %d | Version: %d%n",
            product.id(),
            product.name(),
            product.category(),
            product.price(),
            product.stock(),
            product.version()
        );
    }

    public static void main(String[] args) {

        ProductStore store = new InMemoryProductStore();

        ProductService service = new ProductService(store);

        ProductController controller = new ProductController(service);

        try {

            // CREATE
            ApiResponse<Product> created = controller.create(
                fullInput(
                    "Enterprise Server",
                    "Hardware",
                    125000,
                    8
                )
            );

            Product product = created.data().orElseThrow();

            System.out.println(
                "HTTP " + created.status().code()
                + " " + created.message()
            );

            printProduct(product);

            UUID id = product.id();

            // READ
            ApiResponse<Product> retrieved = controller.get(id);

            System.out.println(
                "HTTP " + retrieved.status().code()
            );

            // PATCH
            ApiResponse<Product> patched = controller.patch(
                id,
                partialInput(
                    Optional.empty(),
                    Optional.empty(),
                    Optional.empty(),
                    Optional.of(20)
                ),
                Optional.of(1L)
            );

            printProduct(patched.data().orElseThrow());

            // PUT
            ApiResponse<Product> replaced = controller.put(
                id,
                fullInput(
                    "Enterprise Server Pro",
                    "Hardware",
                    140000,
                    25
                ),
                Optional.of(2L)
            );

            printProduct(replaced.data().orElseThrow());

            // Add more resources.
            controller.create(
                fullInput(
                    "Security Appliance",
                    "Security",
                    85000,
                    15
                )
            );

            controller.create(
                fullInput(
                    "Cloud Monitoring License",
                    "Software",
                    15000,
                    50
                )
            );

            // FILTER + SORT + PAGINATE
            ProductFilter filter = new ProductFilter(
                Optional.empty(),
                Optional.empty(),
                Optional.of(10000.0),
                Optional.of(150000.0)
            );

            PageRequest pageRequest = new PageRequest(
                1,
                2,
                SortField.PRICE,
                SortDirection.ASCENDING
            );

            PageResponse<Product> page = controller.list(
                filter,
                pageRequest
            );

            System.out.println("\nPaginated products");

            System.out.println(
                "Page: " + page.page()
                + ", Total: " + page.totalItems()
                + ", Pages: " + page.totalPages()
            );

            page.items().forEach(Main::printProduct);

            // Optimistic locking failure.
            try {

                controller.patch(
                    id,
                    partialInput(
                        Optional.empty(),
                        Optional.empty(),
                        Optional.of(150000.0),
                        Optional.empty()
                    ),
                    Optional.of(1L)
                );

            } catch (ApiException error) {

                System.out.println(
                    "Expected conflict: "
                    + error.getStatus().code()
                    + " " + error.getMessage()
                );
            }

            // DELETE
            ApiResponse<Void> deleted = controller.delete(
                id,
                Optional.of(3L)
            );

            System.out.println(
                "HTTP " + deleted.status().code()
                + " " + deleted.message()
            );

            // Deleted resources are not retrievable.
            try {
                controller.get(id);
            } catch (ApiException error) {
                System.out.println(
                    "Expected not found: "
                    + error.getStatus().code()
                );
            }

            // Validation failure.
            try {

                controller.create(
                    fullInput(
                        "Invalid Product",
                        "Hardware",
                        -100,
                        5
                    )
                );

            } catch (ApiException error) {

                System.out.println(
                    "Expected validation error: "
                    + error.getStatus().code()
                    + " " + error.getMessage()
                );
            }

            System.out.println("\nEnterprise REST workflow completed.");

        } catch (ApiException error) {

            System.err.println(
                "HTTP " + error.getStatus().code()
                + ": " + error.getMessage()
            );
        }
    }
}
