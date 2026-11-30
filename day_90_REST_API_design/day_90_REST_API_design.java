import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicLong;
import java.util.stream.Collectors;

/*
 * Enterprise REST API Design
 *
 * Resources, CRUD, HTTP methods, status codes,
 * pagination, filtering, and sorting.
 *
 * Compile:
 * javac --add-modules jdk.httpserver RESTAPI.java
 *
 * Run:
 * java --add-modules jdk.httpserver RESTAPI
 *
 * Tests:
 * java --add-modules jdk.httpserver RESTAPI --test
 */

public class RESTAPI {

    // ------------------------------------------------
    // HTTP STATUS CODES
    // ------------------------------------------------

    enum StatusCode {
        OK(200),
        CREATED(201),
        NO_CONTENT(204),
        BAD_REQUEST(400),
        UNAUTHORIZED(401),
        FORBIDDEN(403),
        NOT_FOUND(404),
        METHOD_NOT_ALLOWED(405),
        CONFLICT(409),
        UNPROCESSABLE(422),
        INTERNAL_ERROR(500);

        private final int value;

        StatusCode(int value) {
            this.value = value;
        }

        public int value() {
            return value;
        }
    }

    // ------------------------------------------------
    // API EXCEPTION
    // ------------------------------------------------

    static class ApiException extends RuntimeException {

        private final StatusCode status;
        private final List<String> details;

        ApiException(StatusCode status, String message) {
            this(status, message, List.of());
        }

        ApiException(
            StatusCode status,
            String message,
            List<String> details
        ) {
            super(message);
            this.status = status;
            this.details = List.copyOf(details);
        }

        StatusCode status() {
            return status;
        }

        List<String> details() {
            return details;
        }
    }

    // ------------------------------------------------
    // DOMAIN MODEL
    // ------------------------------------------------

    record Product(
        long id,
        String name,
        String category,
        double price,
        int stock,
        Instant createdAt,
        Instant updatedAt
    ) {}

    record ProductInput(
        String name,
        String category,
        double price,
        int stock
    ) {}

    record Pagination(
        int page,
        int limit,
        long total,
        long totalPages,
        boolean hasNext,
        boolean hasPrevious
    ) {}

    record ProductPage(
        List<Product> data,
        Pagination pagination
    ) {
        ProductPage {
            data = List.copyOf(data);
        }
    }

    // ------------------------------------------------
    // INPUT VALIDATION
    // ------------------------------------------------

    static ProductInput validate(
        Map<String, Object> input,
        boolean partial
    ) {
        if (input == null) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "JSON body is required."
            );
        }

        Set<String> allowed = Set.of(
            "name", "category", "price", "stock"
        );

        List<String> unknown = input.keySet()
            .stream()
            .filter(key -> !allowed.contains(key))
            .toList();

        if (!unknown.isEmpty()) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Unknown properties.",
                unknown
            );
        }

        Set<String> required = Set.of(
            "name", "category", "price", "stock"
        );

        List<String> missing = required.stream()
            .filter(key -> !input.containsKey(key))
            .toList();

        if (!partial && !missing.isEmpty()) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                "Missing required properties.",
                missing
            );
        }

        if (partial && input.isEmpty()) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "PATCH requires at least one property."
            );
        }

        String name = optionalString(input, "name");
        String category = optionalString(input, "category");

        Double price = optionalDouble(input, "price");
        Integer stock = optionalInteger(input, "stock");

        if (name != null &&
            (name.isBlank() || name.length() > 120)) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                "Invalid product name."
            );
        }

        if (category != null && category.isBlank()) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                "Invalid product category."
            );
        }

        if (price != null &&
            (!Double.isFinite(price) ||
                price < 0 || price > 10000000)) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                "Invalid product price."
            );
        }

        if (stock != null && stock < 0) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                "Stock cannot be negative."
            );
        }

        return new ProductInput(
            name,
            category,
            price == null ? -1 : price,
            stock == null ? -1 : stock
        );
    }

    static String optionalString(
        Map<String, Object> input,
        String key
    ) {
        if (!input.containsKey(key)) return null;

        Object value = input.get(key);

        if (!(value instanceof String text)) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                key + " must be a string."
            );
        }

        return text.trim();
    }

    static Double optionalDouble(
        Map<String, Object> input,
        String key
    ) {
        if (!input.containsKey(key)) return null;

        Object value = input.get(key);

        if (!(value instanceof Number number)) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                key + " must be numeric."
            );
        }

        return number.doubleValue();
    }

    static Integer optionalInteger(
        Map<String, Object> input,
        String key
    ) {
        if (!input.containsKey(key)) return null;

        Object value = input.get(key);

        if (!(value instanceof Number number)) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                key + " must be an integer."
            );
        }

        double decimal = number.doubleValue();

        if (!Double.isFinite(decimal) ||
            decimal != Math.rint(decimal) ||
            decimal > Integer.MAX_VALUE ||
            decimal < Integer.MIN_VALUE) {
            throw new ApiException(
                StatusCode.UNPROCESSABLE,
                key + " must be an integer."
            );
        }

        return (int) decimal;
    }

    // ------------------------------------------------
    // RESOURCE REPOSITORY
    // ------------------------------------------------

    static class ProductRepository {

        private final Map<Long, Product> records =
            new ConcurrentHashMap<>();

        private final AtomicLong sequence =
            new AtomicLong(1);

        Product create(ProductInput input) {

            validateComplete(input);

            long id = sequence.getAndIncrement();
            Instant now = Instant.now();

            Product product = new Product(
                id,
                input.name(),
                input.category(),
                input.price(),
                input.stock(),
                now,
                now
            );

            records.put(id, product);

            return product;
        }

        Product findById(long id) {
            Product product = records.get(id);

            if (product == null) {
                throw new ApiException(
                    StatusCode.NOT_FOUND,
                    "Product not found."
                );
            }

            return product;
        }

        Product replace(long id, ProductInput input) {

            validateComplete(input);

            return records.compute(id, (key, current) -> {
                if (current == null) {
                    throw new ApiException(
                        StatusCode.NOT_FOUND,
                        "Product not found."
                    );
                }

                return new Product(
                    id,
                    input.name(),
                    input.category(),
                    input.price(),
                    input.stock(),
                    current.createdAt(),
                    Instant.now()
                );
            });
        }

        Product patch(long id, ProductInput changes) {

            return records.compute(id, (key, current) -> {

                if (current == null) {
                    throw new ApiException(
                        StatusCode.NOT_FOUND,
                        "Product not found."
                    );
                }

                String name = changes.name() == null
                    ? current.name()
                    : changes.name();

                String category = changes.category() == null
                    ? current.category()
                    : changes.category();

                double price = changes.price() < 0
                    ? current.price()
                    : changes.price();

                int stock = changes.stock() < 0
                    ? current.stock()
                    : changes.stock();

                ProductInput merged = new ProductInput(
                    name, category, price, stock
                );

                validateComplete(merged);

                return new Product(
                    id,
                    name,
                    category,
                    price,
                    stock,
                    current.createdAt(),
                    Instant.now()
                );
            });
        }

        void delete(long id) {

            if (records.remove(id) == null) {
                throw new ApiException(
                    StatusCode.NOT_FOUND,
                    "Product not found."
                );
            }
        }

        ProductPage search(
            int page,
            int limit,
            String category,
            Double minPrice,
            Double maxPrice,
            String sortBy,
            String order
        ) {

            if (page < 1 || limit < 1 || limit > 100) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Invalid pagination parameters."
                );
            }

            if (minPrice != null && minPrice < 0) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Minimum price cannot be negative."
                );
            }

            if (maxPrice != null && maxPrice < 0) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Maximum price cannot be negative."
                );
            }

            if (minPrice != null && maxPrice != null &&
                minPrice > maxPrice) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Invalid price range."
                );
            }

            Comparator<Product> comparator = switch (sortBy) {
                case "id" -> Comparator.comparingLong(Product::id);
                case "name" -> Comparator.comparing(Product::name);
                case "category" ->
                    Comparator.comparing(Product::category);
                case "price" ->
                    Comparator.comparingDouble(Product::price);
                case "stock" ->
                    Comparator.comparingInt(Product::stock);
                default -> throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Unsupported sort field."
                );
            };

            if (!order.equals("asc") &&
                !order.equals("desc")) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Invalid sort order."
                );
            }

            comparator = comparator.thenComparingLong(Product::id);

            if (order.equals("desc")) {
                comparator = comparator.reversed();
            }

            final String selectedCategory = category;

            List<Product> filtered = records.values()
                .stream()
                .filter(product ->
                    selectedCategory == null ||
                    product.category().equalsIgnoreCase(
                        selectedCategory
                    )
                )
                .filter(product ->
                    minPrice == null ||
                    product.price() >= minPrice
                )
                .filter(product ->
                    maxPrice == null ||
                    product.price() <= maxPrice
                )
                .sorted(comparator)
                .toList();

            long total = filtered.size();

            long offset = (long) (page - 1) * limit;

            List<Product> selected = filtered.stream()
                .skip(offset)
                .limit(limit)
                .toList();

            long pages = (total + limit - 1) / limit;

            return new ProductPage(
                selected,
                new Pagination(
                    page,
                    limit,
                    total,
                    pages,
                    offset + limit < total,
                    page > 1
                )
            );
        }

        private void validateComplete(ProductInput input) {

            if (
                input.name() == null ||
                input.category() == null ||
                input.name().isBlank() ||
                input.category().isBlank() ||
                input.name().length() > 120 ||
                !Double.isFinite(input.price()) ||
                input.price() < 0 ||
                input.price() > 10000000 ||
                input.stock() < 0
            ) {
                throw new ApiException(
                    StatusCode.UNPROCESSABLE,
                    "Invalid complete product representation."
                );
            }
        }
    }

    // ------------------------------------------------
    // JSON SERIALIZATION
    // ------------------------------------------------

    static String escape(String value) {
        return value
            .replace("\\", "\\\\")
            .replace("\"", "\\\"")
            .replace("\n", "\\n")
            .replace("\r", "\\r")
            .replace("\t", "\\t");
    }

    static String productJson(Product p) {
        return """
            {
              "id": %d,
              "name": "%s",
              "category": "%s",
              "price": %.2f,
              "stock": %d,
              "createdAt": "%s",
              "updatedAt": "%s"
            }
            """.formatted(
                p.id(),
                escape(p.name()),
                escape(p.category()),
                p.price(),
                p.stock(),
                p.createdAt(),
                p.updatedAt()
            ).trim();
    }

    static String pageJson(ProductPage page) {

        String data = page.data().stream()
            .map(RESTAPI::productJson)
            .collect(Collectors.joining(","));

        Pagination p = page.pagination();

        return """
            {
              "data": [%s],
              "pagination": {
                "page": %d,
                "limit": %d,
                "total": %d,
                "totalPages": %d,
                "hasNext": %b,
                "hasPrevious": %b
              }
            }
            """.formatted(
                data,
                p.page(),
                p.limit(),
                p.total(),
                p.totalPages(),
                p.hasNext(),
                p.hasPrevious()
            );
    }

    // ------------------------------------------------
    // SIMPLE JSON REQUEST PARSER
    // ------------------------------------------------

    /*
     * Supports the scalar JSON properties used by this
     * application. It rejects arrays, nested objects,
     * duplicate keys, malformed values, and unsupported
     * escape sequences.
     *
     * A production application should use a maintained
     * JSON parser and schema validation library.
     */

    static Map<String, Object> parseJson(String json) {

        Map<String, Object> result = new LinkedHashMap<>();

        int[] position = {0};

        skipWhitespace(json, position);

        expect(json, position, '{');

        skipWhitespace(json, position);

        if (peek(json, position) == '}') {
            position[0]++;
            return result;
        }

        while (true) {

            skipWhitespace(json, position);

            String key = parseString(json, position);

            if (result.containsKey(key)) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Duplicate JSON property."
                );
            }

            skipWhitespace(json, position);
            expect(json, position, ':');
            skipWhitespace(json, position);

            char next = peek(json, position);

            Object value;

            if (next == '"') {
                value = parseString(json, position);
            } else {
                value = parseNumber(json, position);
            }

            result.put(key, value);

            skipWhitespace(json, position);

            if (peek(json, position) == '}') {
                position[0]++;
                break;
            }

            expect(json, position, ',');
        }

        skipWhitespace(json, position);

        if (position[0] != json.length()) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Unexpected trailing JSON content."
            );
        }

        return result;
    }

    static void skipWhitespace(String json, int[] pos) {
        while (
            pos[0] < json.length() &&
            Character.isWhitespace(json.charAt(pos[0]))
        ) {
            pos[0]++;
        }
    }

    static char peek(String json, int[] pos) {
        if (pos[0] >= json.length()) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Unexpected end of JSON."
            );
        }

        return json.charAt(pos[0]);
    }

    static void expect(
        String json,
        int[] pos,
        char expected
    ) {
        if (peek(json, pos) != expected) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Malformed JSON."
            );
        }

        pos[0]++;
    }

    static String parseString(String json, int[] pos) {
        expect(json, pos, '"');

        StringBuilder output = new StringBuilder();

        while (pos[0] < json.length()) {
            char c = json.charAt(pos[0]++);

            if (c == '"') {
                return output.toString();
            }

            if (c == '\\') {
                if (pos[0] >= json.length()) {
                    break;
                }

                char escaped = json.charAt(pos[0]++);

                switch (escaped) {
                    case '"', '\\', '/' -> output.append(escaped);
                    case 'n' -> output.append('\n');
                    case 'r' -> output.append('\r');
                    case 't' -> output.append('\t');
                    default -> throw new ApiException(
                        StatusCode.BAD_REQUEST,
                        "Unsupported JSON escape."
                    );
                }

            } else if (c < 32) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Invalid JSON string character."
                );
            } else {
                output.append(c);
            }
        }

        throw new ApiException(
            StatusCode.BAD_REQUEST,
            "Unterminated JSON string."
        );
    }

    static Number parseNumber(String json, int[] pos) {

        int start = pos[0];

        while (
            pos[0] < json.length() &&
            "-+.0123456789eE".indexOf(
                json.charAt(pos[0])
            ) >= 0
        ) {
            pos[0]++;
        }

        if (start == pos[0]) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Expected a JSON number or string."
            );
        }

        try {
            double value = Double.parseDouble(
                json.substring(start, pos[0])
            );

            if (!Double.isFinite(value)) {
                throw new NumberFormatException();
            }

            return value;

        } catch (NumberFormatException error) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Invalid JSON number."
            );
        }
    }

    // ------------------------------------------------
    // HTTP QUERY PARAMETERS
    // ------------------------------------------------

    static Map<String, String> parseQuery(String query) {

        Map<String, String> parameters = new LinkedHashMap<>();

        if (query == null || query.isBlank()) {
            return parameters;
        }

        for (String part : query.split("&")) {

            String[] pair = part.split("=", 2);

            String key = URLDecoder.decode(
                pair[0],
                StandardCharsets.UTF_8
            );

            String value = pair.length > 1
                ? URLDecoder.decode(
                    pair[1],
                    StandardCharsets.UTF_8
                )
                : "";

            if (parameters.putIfAbsent(key, value) != null) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Duplicate query parameter: " + key
                );
            }
        }

        return parameters;
    }

    static int integerParameter(
        Map<String, String> query,
        String key,
        int fallback
    ) {
        if (!query.containsKey(key)) return fallback;

        try {
            String value = query.get(key);

            if (!value.matches("[1-9][0-9]*")) {
                throw new NumberFormatException();
            }

            return Integer.parseInt(value);

        } catch (NumberFormatException error) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Invalid parameter: " + key
            );
        }
    }

    static Double decimalParameter(
        Map<String, String> query,
        String key
    ) {
        if (!query.containsKey(key)) return null;

        try {
            String value = query.get(key);

            if (value.isBlank()) {
                throw new NumberFormatException();
            }

            double result = Double.parseDouble(value);

            if (!Double.isFinite(result)) {
                throw new NumberFormatException();
            }

            return result;

        } catch (NumberFormatException error) {
            throw new ApiException(
                StatusCode.BAD_REQUEST,
                "Invalid parameter: " + key
            );
        }
    }

    // ------------------------------------------------
    // HTTP SERVER
    // ------------------------------------------------

    static class ApiServer {

        private final ProductRepository repository =
            new ProductRepository();

        private final HttpServer server;

        ApiServer(int port) throws IOException {

            server = HttpServer.create(
                new InetSocketAddress("127.0.0.1", port),
                100
            );

            server.createContext(
                "/api/v1/products",
                this::handle
            );

            server.setExecutor(
                Executors.newFixedThreadPool(8)
            );

            seed();
        }

        private void seed() {
            repository.create(new ProductInput(
                "Laptop Pro", "Electronics", 85000, 12
            ));

            repository.create(new ProductInput(
                "Office Chair", "Furniture", 12000, 8
            ));

            repository.create(new ProductInput(
                "Monitor", "Electronics", 22000, 15
            ));
        }

        void start() {
            server.start();

            System.out.println(
                "REST API listening at http://127.0.0.1:" +
                server.getAddress().getPort()
            );
        }

        void stop() {
            server.stop(1);
        }

        private void handle(HttpExchange exchange)
            throws IOException {

            try {
                String path = exchange.getRequestURI().getPath();
                String method = exchange.getRequestMethod();

                String prefix = "/api/v1/products";

                if (!path.equals(prefix) &&
                    !path.matches(
                        "/api/v1/products/[1-9][0-9]*"
                    )) {
                    throw new ApiException(
                        StatusCode.NOT_FOUND,
                        "Resource not found."
                    );
                }

                Map<String, String> query = parseQuery(
                    exchange.getRequestURI().getRawQuery()
                );

                String response;

                if (path.equals(prefix)) {

                    if (method.equals("GET")) {
                        ProductPage result = repository.search(
                            integerParameter(query, "page", 1),
                            integerParameter(query, "limit", 10),
                            query.get("category"),
                            decimalParameter(query, "min_price"),
                            decimalParameter(query, "max_price"),
                            query.getOrDefault("sort_by", "id"),
                            query.getOrDefault("order", "asc")
                        );

                        response = pageJson(result);

                        send(
                            exchange,
                            StatusCode.OK,
                            response
                        );

                        return;
                    }

                    if (method.equals("POST")) {
                        Map<String, Object> input = readBody(exchange);

                        Product product = repository.create(
                            validate(input, false)
                        );

                        exchange.getResponseHeaders().set(
                            "Location",
                            prefix + "/" + product.id()
                        );

                        send(
                            exchange,
                            StatusCode.CREATED,
                            productJson(product)
                        );

                        return;
                    }

                    throw new ApiException(
                        StatusCode.METHOD_NOT_ALLOWED,
                        "Method not allowed for collection."
                    );
                }

                long id = Long.parseLong(
                    path.substring(prefix.length() + 1)
                );

                switch (method) {

                    case "GET" -> response = productJson(
                        repository.findById(id)
                    );

                    case "PUT" -> {
                        ProductInput input = validate(
                            readBody(exchange),
                            false
                        );

                        response = productJson(
                            repository.replace(id, input)
                        );
                    }

                    case "PATCH" -> {
                        ProductInput input = validate(
                            readBody(exchange),
                            true
                        );

                        response = productJson(
                            repository.patch(id, input)
                        );
                    }

                    case "DELETE" -> {
                        repository.delete(id);

                        send(
                            exchange,
                            StatusCode.NO_CONTENT,
                            null
                        );

                        return;
                    }

                    default -> throw new ApiException(
                        StatusCode.METHOD_NOT_ALLOWED,
                        "Method not allowed."
                    );
                }

                send(exchange, StatusCode.OK, response);

            } catch (ApiException error) {

                String details = error.details().isEmpty()
                    ? ""
                    : ",\"details\":" + error.details().stream()
                        .map(value -> "\"" + escape(value) + "\"")
                        .collect(Collectors.joining(",", "[", "]"));

                send(
                    exchange,
                    error.status(),
                    "{\"error\":\"" + escape(error.getMessage()) +
                    "\",\"status\":" + error.status().value() +
                    details + "}"
                );

            } catch (Exception error) {

                System.err.println(
                    "Request failure: " + error.getMessage()
                );

                send(
                    exchange,
                    StatusCode.INTERNAL_ERROR,
                    "{\"error\":\"Internal server error\"}"
                );
            }
        }

        private Map<String, Object> readBody(
            HttpExchange exchange
        ) throws IOException {

            String contentType = exchange.getRequestHeaders()
                .getFirst("Content-Type");

            if (
                contentType == null ||
                !contentType.toLowerCase().startsWith(
                    "application/json"
                )
            ) {
                throw new ApiException(
                    StatusCode.BAD_REQUEST,
                    "Content-Type must be application/json."
                );
            }

            try (InputStream input = exchange.getRequestBody()) {

                byte[] bytes = input.readNBytes(1024 * 1024 + 1);

                if (bytes.length == 0 ||
                    bytes.length > 1024 * 1024) {
                    throw new ApiException(
                        StatusCode.BAD_REQUEST,
                        "Request body size is invalid."
                    );
                }

                String json = new String(
                    bytes,
                    StandardCharsets.UTF_8
                );

                return parseJson(json);
            }
        }

        private void send(
            HttpExchange exchange,
            StatusCode status,
            String body
        ) throws IOException {

            exchange.getResponseHeaders().set(
                "X-Content-Type-Options",
                "nosniff"
            );

            exchange.getResponseHeaders().set(
                "Cache-Control",
                "no-store"
            );

            if (body == null) {
                exchange.sendResponseHeaders(
                    status.value(),
                    -1
                );

                exchange.close();
                return;
            }

            exchange.getResponseHeaders().set(
                "Content-Type",
                "application/json; charset=utf-8"
            );

            byte[] bytes = body.getBytes(
                StandardCharsets.UTF_8
            );

            exchange.sendResponseHeaders(
                status.value(),
                bytes.length
            );

            try (OutputStream output = exchange.getResponseBody()) {
                output.write(bytes);
            }
        }
    }

    // ------------------------------------------------
    // TESTING
    // ------------------------------------------------

    static void runTests() {

        ProductRepository repository = new ProductRepository();

        Product product = repository.create(
            new ProductInput(
                "Test Laptop",
                "Electronics",
                50000,
                10
            )
        );

        assert product.id() == 1;

        Product updated = repository.patch(
            1,
            new ProductInput(
                null,
                null,
                45000,
                -1
            )
        );

        assert updated.price() == 45000;
        assert updated.stock() == 10;

        ProductPage result = repository.search(
            1,
            10,
            "Electronics",
            null,
            null,
            "price",
            "desc"
        );

        assert result.pagination().total() == 1;

        repository.delete(1);

        boolean notFound = false;

        try {
            repository.findById(1);
        } catch (ApiException error) {
            notFound = error.status() == StatusCode.NOT_FOUND;
        }

        assert notFound;

        boolean invalid = false;

        try {
            repository.create(
                new ProductInput(
                    "Invalid",
                    "Test",
                    -1,
                    2
                )
            );
        } catch (ApiException error) {
            invalid = true;
        }

        assert invalid;

        System.out.println(
            "All Java 17 REST API tests passed."
        );
    }

    // ------------------------------------------------
    // MAIN
    // ------------------------------------------------

    public static void main(String[] args) throws Exception {

        if (args.length > 0 && args[0].equals("--test")) {
            runTests();
            return;
        }

        int port = 8000;

        if (args.length > 0) {
            try {
                port = Integer.parseInt(args[0]);
            } catch (NumberFormatException error) {
                throw new IllegalArgumentException(
                    "Port must be an integer."
                );
            }
        }

        if (port < 1024 || port > 65535) {
            throw new IllegalArgumentException(
                "Port must be between 1024 and 65535."
            );
        }

        ApiServer server = new ApiServer(port);

        Runtime.getRuntime().addShutdownHook(
            new Thread(server::stop)
        );

        server.start();
    }
}
