/*
 * Backend System Testing Framework
 *
 * Demonstrates:
 * 1. Unit testing
 * 2. Integration testing
 * 3. API testing
 * 4. Database testing
 *
 * Requirements:
 * Java 17+
 *
 * Compile:
 * javac BackendTesting.java
 *
 * Run:
 * java BackendTesting
 */

import java.sql.*;
import java.util.*;
import java.util.function.Supplier;
import com.sun.net.httpserver.HttpServer;
import com.sun.net.httpserver.HttpExchange;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

// ============================================================
// MAIN CLASS
// ============================================================

public class BackendTesting {

    // ========================================================
    // USER MODEL
    // ========================================================

    record User(int id, String name, String email) {}

    // ========================================================
    // APPLICATION SERVICE
    // ========================================================

    static class UserService {

        private final Map<Integer, User> users = new HashMap<>();
        private int nextId = 1;

        public User createUser(String name, String email) {

            if (name == null || name.isBlank()) {
                throw new IllegalArgumentException(
                    "Name cannot be empty"
                );
            }

            if (email == null ||
                !email.trim().matches(
                    "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
                )) {

                throw new IllegalArgumentException(
                    "Invalid email"
                );
            }

            String normalizedEmail =
                email.trim().toLowerCase(Locale.ROOT);

            boolean duplicate = users.values()
                .stream()
                .anyMatch(user ->
                    user.email().equals(normalizedEmail)
                );

            if (duplicate) {
                throw new IllegalArgumentException(
                    "Duplicate email"
                );
            }

            User user = new User(
                nextId++,
                name.trim(),
                normalizedEmail
            );

            users.put(user.id(), user);

            return user;
        }

        public Optional<User> getUser(int id) {

            if (id <= 0) {
                throw new IllegalArgumentException(
                    "Invalid user ID"
                );
            }

            return Optional.ofNullable(users.get(id));
        }

        public boolean deleteUser(int id) {

            if (id <= 0) {
                throw new IllegalArgumentException(
                    "Invalid user ID"
                );
            }

            return users.remove(id) != null;
        }
    }

    // ========================================================
    // DATABASE REPOSITORY
    // ========================================================

    static class UserRepository implements AutoCloseable {

        private final Connection connection;

        UserRepository() throws SQLException {

            connection = DriverManager.getConnection(
                "jdbc:sqlite::memory:"
            );

            try (Statement statement =
                    connection.createStatement()) {

                statement.execute("""
                    CREATE TABLE users (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        name TEXT NOT NULL,
                        email TEXT NOT NULL UNIQUE
                    )
                """);
            }
        }

        public int create(String name, String email)
                throws SQLException {

            String sql = """
                INSERT INTO users (name, email)
                VALUES (?, ?)
            """;

            try (PreparedStatement statement =
                    connection.prepareStatement(
                        sql,
                        Statement.RETURN_GENERATED_KEYS
                    )) {

                statement.setString(1, name);
                statement.setString(2, email);

                statement.executeUpdate();

                try (ResultSet keys =
                        statement.getGeneratedKeys()) {

                    if (keys.next()) {
                        return keys.getInt(1);
                    }
                }

                throw new SQLException(
                    "Generated ID unavailable"
                );
            }
        }

        public Optional<User> findById(int id)
                throws SQLException {

            String sql = """
                SELECT id, name, email
                FROM users
                WHERE id = ?
            """;

            try (PreparedStatement statement =
                    connection.prepareStatement(sql)) {

                statement.setInt(1, id);

                try (ResultSet result =
                        statement.executeQuery()) {

                    if (result.next()) {
                        return Optional.of(
                            new User(
                                result.getInt("id"),
                                result.getString("name"),
                                result.getString("email")
                            )
                        );
                    }

                    return Optional.empty();
                }
            }
        }

        public int count() throws SQLException {

            try (Statement statement =
                    connection.createStatement();
                 ResultSet result =
                    statement.executeQuery(
                        "SELECT COUNT(*) FROM users"
                    )) {

                result.next();
                return result.getInt(1);
            }
        }

        @Override
        public void close() throws SQLException {
            connection.close();
        }
    }

    // ========================================================
    // API SERVER
    // ========================================================

    static HttpServer createServer(UserService service)
            throws IOException {

        HttpServer server = HttpServer.create(
            new InetSocketAddress("127.0.0.1", 0),
            0
        );

        server.createContext("/users", exchange -> {

            exchange.getResponseHeaders().set(
                "Content-Type",
                "application/json; charset=UTF-8"
            );

            exchange.getResponseHeaders().set(
                "Cache-Control",
                "no-store"
            );

            String method = exchange.getRequestMethod();
            URI uri = exchange.getRequestURI();
            String path = uri.getPath();

            try {

                if ("POST".equals(method) &&
                    "/users".equals(path)) {

                    byte[] bytes = exchange.getRequestBody()
                        .readNBytes(65537);

                    if (bytes.length > 65536) {
                        send(exchange, 413,
                            "{\"error\":\"Request too large\"}");
                        return;
                    }

                    String body = new String(
                        bytes,
                        StandardCharsets.UTF_8
                    );

                    String name = extractJsonField(
                        body,
                        "name"
                    );

                    String email = extractJsonField(
                        body,
                        "email"
                    );

                    User user = service.createUser(
                        name,
                        email
                    );

                    send(exchange, 201,
                        userJson(user));

                    return;
                }

                if ("GET".equals(method) &&
                    path.matches("/users/[0-9]+")) {

                    int id = Integer.parseInt(
                        path.substring("/users/".length())
                    );

                    Optional<User> user =
                        service.getUser(id);

                    if (user.isEmpty()) {
                        send(exchange, 404,
                            "{\"error\":\"User not found\"}");
                    } else {
                        send(exchange, 200,
                            userJson(user.get()));
                    }

                    return;
                }

                send(exchange, 404,
                    "{\"error\":\"Route not found\"}");

            } catch (IllegalArgumentException error) {

                send(exchange, 400,
                    "{\"error\":\"Invalid input\"}");

            } catch (Exception error) {

                send(exchange, 500,
                    "{\"error\":\"Internal server error\"}");

            } finally {
                exchange.close();
            }
        });

        return server;
    }

    private static String extractJsonField(
            String json,
            String field) {

        String key = "\"" + field + "\"";

        int position = json.indexOf(key);

        if (position < 0) {
            throw new IllegalArgumentException(
                "Missing field"
            );
        }

        int colon = json.indexOf(':', position + key.length());

        if (colon < 0) {
            throw new IllegalArgumentException(
                "Invalid JSON"
            );
        }

        int start = json.indexOf('"', colon + 1);

        if (start < 0) {
            throw new IllegalArgumentException(
                "Invalid JSON"
            );
        }

        int end = json.indexOf('"', start + 1);

        if (end < 0) {
            throw new IllegalArgumentException(
                "Invalid JSON"
            );
        }

        return json.substring(start + 1, end);
    }

    private static String userJson(User user) {
        return "{\"id\":" + user.id()
            + ",\"name\":\"" + escape(user.name())
            + "\",\"email\":\"" + escape(user.email())
            + "\"}";
    }

    private static String escape(String value) {
        return value.replace("\\", "\\\\")
            .replace("\"", "\\\"");
    }

    private static void send(
            HttpExchange exchange,
            int status,
            String body) throws IOException {

        byte[] bytes = body.getBytes(
            StandardCharsets.UTF_8
        );

        exchange.sendResponseHeaders(
            status,
            bytes.length
        );

        exchange.getResponseBody().write(bytes);
    }

    // ========================================================
    // TEST FRAMEWORK
    // ========================================================

    static class TestRunner {

        int passed = 0;
        int failed = 0;

        void run(String name, Runnable test) {

            try {
                test.run();
                passed++;

                System.out.println("[PASS] " + name);

            } catch (Throwable error) {
                failed++;

                System.err.println(
                    "[FAIL] " + name + ": " +
                    error.getMessage()
                );
            }
        }

        void expect(boolean condition, String message) {

            if (!condition) {
                throw new AssertionError(message);
            }
        }

        void summary() {

            System.out.println("\nTEST RESULTS");
            System.out.println("Passed: " + passed);
            System.out.println("Failed: " + failed);
            System.out.println("Total: " + (passed + failed));
        }
    }

    // ========================================================
    // UNIT TESTS
    // ========================================================

    static void unitTests(TestRunner runner) {

        runner.run("Create user", () -> {

            UserService service = new UserService();

            User user = service.createUser(
                "Atul",
                "atul@example.com"
            );

            runner.expect(user.id() == 1, "Incorrect ID");
            runner.expect(
                user.name().equals("Atul"),
                "Incorrect name"
            );
        });

        runner.run("Email normalization", () -> {

            UserService service = new UserService();

            User user = service.createUser(
                "Atul",
                "ATUL@EXAMPLE.COM"
            );

            runner.expect(
                user.email().equals("atul@example.com"),
                "Normalization failed"
            );
        });

        runner.run("Reject empty name", () -> {

            UserService service = new UserService();

            try {
                service.createUser("", "a@example.com");
                throw new AssertionError("Empty name accepted");
            } catch (IllegalArgumentException expected) {
                // Expected validation failure.
            }
        });

        runner.run("Reject duplicate email", () -> {

            UserService service = new UserService();

            service.createUser("A", "a@example.com");

            try {
                service.createUser("B", "a@example.com");
                throw new AssertionError("Duplicate accepted");
            } catch (IllegalArgumentException expected) {
                // Expected validation failure.
            }
        });

        runner.run("Delete user", () -> {

            UserService service = new UserService();

            User user = service.createUser(
                "Delete",
                "delete@example.com"
            );

            runner.expect(
                service.deleteUser(user.id()),
                "Deletion failed"
            );
        });
    }

    // ========================================================
    // DATABASE TESTS
    // ========================================================

    static void databaseTests(TestRunner runner) {

        runner.run("Insert database record", () -> {

            try (UserRepository repository =
                    new UserRepository()) {

                int id = repository.create(
                    "Database",
                    "database@example.com"
                );

                Optional<User> user =
                    repository.findById(id);

                runner.expect(
                    user.isPresent(),
                    "Record missing"
                );

                runner.expect(
                    user.get().name().equals("Database"),
                    "Incorrect database name"
                );

            } catch (SQLException error) {
                throw new RuntimeException(error);
            }
        });

        runner.run("Unique email constraint", () -> {

            try (UserRepository repository =
                    new UserRepository()) {

                repository.create("A", "a@example.com");

                try {
                    repository.create("B", "a@example.com");
                    throw new AssertionError(
                        "Duplicate accepted"
                    );
                } catch (SQLException expected) {
                    // Expected database constraint failure.
                }

            } catch (SQLException error) {
                throw new RuntimeException(error);
            }
        });

        runner.run("Database count", () -> {

            try (UserRepository repository =
                    new UserRepository()) {

                repository.create("A", "a@example.com");
                repository.create("B", "b@example.com");

                runner.expect(
                    repository.count() == 2,
                    "Incorrect count"
                );

            } catch (SQLException error) {
                throw new RuntimeException(error);
            }
        });
    }

    // ========================================================
    // INTEGRATION TESTS
    // ========================================================

    static void integrationTests(TestRunner runner) {

        runner.run("Create and retrieve workflow", () -> {

            UserService service = new UserService();

            User created = service.createUser(
                "Integration",
                "integration@example.com"
            );

            Optional<User> retrieved =
                service.getUser(created.id());

            runner.expect(
                retrieved.isPresent(),
                "Retrieval failed"
            );

            runner.expect(
                retrieved.get().email().equals(created.email()),
                "Data mismatch"
            );
        });

        runner.run("Create and delete workflow", () -> {

            UserService service = new UserService();

            User user = service.createUser(
                "Temporary",
                "temporary@example.com"
            );

            runner.expect(
                service.deleteUser(user.id()),
                "Deletion failed"
            );

            runner.expect(
                service.getUser(user.id()).isEmpty(),
                "Deleted user still exists"
            );
        });
    }

    // ========================================================
    // API TESTS
    // ========================================================

    static void apiTests(TestRunner runner) {

        runner.run("POST API creates user", () -> {

            try {

                UserService service = new UserService();

                HttpServer server = createServer(service);
                server.start();

                try {
                    int port = server.getAddress().getPort();

                    HttpClient client =
                        HttpClient.newHttpClient();

                    HttpRequest request =
                        HttpRequest.newBuilder()
                            .uri(URI.create(
                                "http://127.0.0.1:" +
                                port + "/users"
                            ))
                            .header(
                                "Content-Type",
                                "application/json"
                            )
                            .POST(
                                HttpRequest.BodyPublishers.ofString(
                                    "{\"name\":\"API User\","
                                    + "\"email\":\"api@example.com\"}"
                                )
                            )
                            .build();

                    HttpResponse<String> response =
                        client.send(
                            request,
                            HttpResponse.BodyHandlers.ofString()
                        );

                    runner.expect(
                        response.statusCode() == 201,
                        "Expected HTTP 201"
                    );

                    runner.expect(
                        response.body().contains(
                            "api@example.com"
                        ),
                        "Incorrect response"
                    );

                } finally {
                    server.stop(0);
                }

            } catch (Exception error) {
                throw new RuntimeException(error);
            }
        });

        runner.run("GET API returns 404", () -> {

            try {

                UserService service = new UserService();

                HttpServer server = createServer(service);
                server.start();

                try {
                    int port = server.getAddress().getPort();

                    HttpClient client =
                        HttpClient.newHttpClient();

                    HttpRequest request =
                        HttpRequest.newBuilder()
                            .uri(URI.create(
                                "http://127.0.0.1:" +
                                port + "/users/999"
                            ))
                            .GET()
                            .build();

                    HttpResponse<String> response =
                        client.send(
                            request,
                            HttpResponse.BodyHandlers.ofString()
                        );

                    runner.expect(
                        response.statusCode() == 404,
                        "Expected HTTP 404"
                    );

                } finally {
                    server.stop(0);
                }

            } catch (Exception error) {
                throw new RuntimeException(error);
            }
        });
    }

    // ========================================================
    // MAIN
    // ========================================================

    public static void main(String[] args) {

        TestRunner runner = new TestRunner();

        System.out.println("\nUNIT TESTS");
        unitTests(runner);

        System.out.println("\nDATABASE TESTS");
        databaseTests(runner);

        System.out.println("\nINTEGRATION TESTS");
        integrationTests(runner);

        System.out.println("\nAPI TESTS");
        apiTests(runner);

        runner.summary();

        if (runner.failed > 0) {
            System.exit(1);
        }
    }
}
