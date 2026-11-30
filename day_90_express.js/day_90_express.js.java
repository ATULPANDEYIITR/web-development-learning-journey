import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Pattern;

/*
 * Enterprise HTTP Request Processing Architecture
 *
 * Java 17 standalone implementation inspired by Express.js.
 *
 * Features:
 * - HTTP request and response models
 * - Middleware chain
 * - Route registry
 * - Controllers
 * - Service and repository layers
 * - Authentication policy
 * - Validation
 * - Centralized exception handling
 * - Concurrent in-memory storage
 *
 * Compile:
 * javac --release 17 ExpressEnterprise.java
 *
 * Run:
 * java ExpressEnterprise
 */

public class ExpressEnterprise {

    // ---------------------------------------------------
    // HTTP Domain Types
    // ---------------------------------------------------

    enum HttpMethod {
        GET, POST, PUT, PATCH, DELETE
    }

    enum RequestState {
        RECEIVED, PROCESSING, COMPLETED, FAILED
    }

    record ApiError(
        String code,
        String message,
        String requestId
    ) {}

    record User(
        int id,
        String name,
        String email,
        boolean active,
        Instant createdAt
    ) {}

    // ---------------------------------------------------
    // Exceptions
    // ---------------------------------------------------

    static class HttpException extends RuntimeException {

        private final int statusCode;
        private final String code;

        HttpException(
            int statusCode,
            String code,
            String message
        ) {
            super(message);
            this.statusCode = statusCode;
            this.code = code;
        }

        int statusCode() {
            return statusCode;
        }

        String code() {
            return code;
        }
    }

    static class ValidationException extends HttpException {

        ValidationException(String message) {
            super(400, "VALIDATION_ERROR", message);
        }
    }

    static class ResourceNotFoundException extends HttpException {

        ResourceNotFoundException(String message) {
            super(404, "NOT_FOUND", message);
        }
    }

    // ---------------------------------------------------
    // Request Context
    // ---------------------------------------------------

    static final class Request {

        private final HttpMethod method;
        private final String path;
        private final Map<String, String> headers;
        private final Map<String, String> body;

        private final Map<String, String> params =
            new HashMap<>();

        private final Map<String, Object> attributes =
            new ConcurrentHashMap<>();

        private final String requestId;

        private RequestState state = RequestState.RECEIVED;

        Request(
            HttpMethod method,
            String path,
            Map<String, String> headers,
            Map<String, String> body,
            String requestId
        ) {

            this.method = Objects.requireNonNull(method);
            this.path = Objects.requireNonNull(path);

            if (!path.startsWith("/") || path.contains("?")) {
                throw new IllegalArgumentException(
                    "Path must be a normalized absolute path"
                );
            }

            this.headers = new HashMap<>();

            headers.forEach((key, value) ->
                this.headers.put(
                    key.toLowerCase(),
                    value
                )
            );

            this.body = Collections.unmodifiableMap(
                new HashMap<>(body)
            );

            this.requestId = requestId;
        }

        HttpMethod method() {
            return method;
        }

        String path() {
            return path;
        }

        String requestId() {
            return requestId;
        }

        Map<String, String> headers() {
            return Collections.unmodifiableMap(headers);
        }

        Map<String, String> body() {
            return body;
        }

        Map<String, String> params() {
            return params;
        }

        Map<String, Object> attributes() {
            return attributes;
        }

        RequestState state() {
            return state;
        }
    }

    // ---------------------------------------------------
    // Response Model
    // ---------------------------------------------------

    record Response(
        int statusCode,
        Map<String, String> headers,
        Object body
    ) {

        Response {
            if (statusCode < 100 || statusCode > 599) {
                throw new IllegalArgumentException(
                    "Invalid HTTP status"
                );
            }

            headers = Collections.unmodifiableMap(
                new LinkedHashMap<>(headers)
            );
        }

        static Response json(int status, Object body) {

            return new Response(
                status,
                Map.of("Content-Type", "application/json"),
                body
            );
        }
    }

    // ---------------------------------------------------
    // Middleware Contract
    // ---------------------------------------------------

    @FunctionalInterface
    interface Next {
        Response proceed();
    }

    @FunctionalInterface
    interface Middleware {
        Response handle(Request request, Next next);
    }

    // ---------------------------------------------------
    // Middleware Implementations
    // ---------------------------------------------------

    static final class RequestIdMiddleware implements Middleware {

        @Override
        public Response handle(Request request, Next next) {

            Response response = next.proceed();

            Map<String, String> headers =
                new LinkedHashMap<>(response.headers());

            headers.put(
                "X-Request-ID",
                request.requestId()
            );

            return new Response(
                response.statusCode(),
                headers,
                response.body()
            );
        }
    }

    static final class SecurityMiddleware implements Middleware {

        @Override
        public Response handle(Request request, Next next) {

            Response response = next.proceed();

            Map<String, String> headers =
                new LinkedHashMap<>(response.headers());

            headers.put("X-Content-Type-Options", "nosniff");
            headers.put("X-Frame-Options", "DENY");
            headers.put("Referrer-Policy", "no-referrer");

            return new Response(
                response.statusCode(),
                headers,
                response.body()
            );
        }
    }

    static final class AuthenticationMiddleware implements Middleware {

        private final String expectedToken;

        AuthenticationMiddleware(String expectedToken) {
            this.expectedToken = expectedToken;
        }

        @Override
        public Response handle(Request request, Next next) {

            if (!request.path().startsWith("/admin")) {
                return next.proceed();
            }

            String authorization =
                request.headers().getOrDefault(
                    "authorization",
                    ""
                );

            if (!authorization.startsWith("Bearer ") ||
                !constantTimeEquals(
                    authorization.substring(7),
                    expectedToken
                )) {

                throw new HttpException(
                    401,
                    "UNAUTHORIZED",
                    "Administrator authentication required"
                );
            }

            request.attributes().put("role", "ADMIN");

            return next.proceed();
        }

        private static boolean constantTimeEquals(
            String first,
            String second
        ) {

            return java.security.MessageDigest.isEqual(
                first.getBytes(
                    java.nio.charset.StandardCharsets.UTF_8
                ),
                second.getBytes(
                    java.nio.charset.StandardCharsets.UTF_8
                )
            );
        }
    }

    // ---------------------------------------------------
    // Repository Layer
    // ---------------------------------------------------

    interface UserRepository {

        User save(User user);

        Optional<User> findById(int id);

        List<User> findAll();

        boolean delete(int id);
    }

    static final class InMemoryUserRepository
        implements UserRepository {

        private final Map<Integer, User> users =
            new ConcurrentHashMap<>();

        private final AtomicInteger sequence =
            new AtomicInteger(1);

        @Override
        public User save(User user) {

            boolean duplicate = users.values()
                .stream()
                .anyMatch(existing ->
                    existing.email().equalsIgnoreCase(
                        user.email()
                    )
                );

            if (duplicate) {
                throw new HttpException(
                    409,
                    "DUPLICATE_EMAIL",
                    "Email already registered"
                );
            }

            int id = sequence.getAndIncrement();

            User stored = new User(
                id,
                user.name(),
                user.email(),
                user.active(),
                Instant.now()
            );

            users.put(id, stored);

            return stored;
        }

        @Override
        public Optional<User> findById(int id) {
            return Optional.ofNullable(users.get(id));
        }

        @Override
        public List<User> findAll() {

            return users.values()
                .stream()
                .sorted(
                    java.util.Comparator.comparingInt(User::id)
                )
                .toList();
        }

        @Override
        public boolean delete(int id) {
            return users.remove(id) != null;
        }
    }

    // ---------------------------------------------------
    // Service Layer
    // ---------------------------------------------------

    static final class UserService {

        private static final Pattern EMAIL_PATTERN =
            Pattern.compile(
                "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
            );

        private final UserRepository repository;

        UserService(UserRepository repository) {
            this.repository = repository;
        }

        User create(Map<String, String> input) {

            String name = input.get("name");
            String email = input.get("email");

            if (name == null ||
                name.isBlank() ||
                name.trim().length() > 100) {

                throw new ValidationException(
                    "Name must contain 1 to 100 characters"
                );
            }

            if (email == null ||
                email.length() > 254 ||
                !EMAIL_PATTERN.matcher(email.trim()).matches()) {

                throw new ValidationException(
                    "Valid email address is required"
                );
            }

            User user = new User(
                0,
                name.trim(),
                email.trim().toLowerCase(),
                true,
                Instant.now()
            );

            return repository.save(user);
        }

        User get(int id) {

            return repository.findById(id)
                .orElseThrow(() ->
                    new ResourceNotFoundException(
                        "User does not exist"
                    )
                );
        }

        List<User> list() {
            return repository.findAll();
        }

        void remove(int id) {

            if (!repository.delete(id)) {
                throw new ResourceNotFoundException(
                    "User does not exist"
                );
            }
        }
    }

    // ---------------------------------------------------
    // Controller Layer
    // ---------------------------------------------------

    static final class UserController {

        private final UserService service;

        UserController(UserService service) {
            this.service = service;
        }

        Response create(Request request) {

            User user = service.create(request.body());

            return Response.json(
                201,
                Map.of(
                    "success", true,
                    "data", user
                )
            );
        }

        Response get(Request request) {

            int id = parseId(request.params().get("id"));

            return Response.json(
                200,
                Map.of(
                    "success", true,
                    "data", service.get(id)
                )
            );
        }

        Response list(Request request) {

            List<User> users = service.list();

            return Response.json(
                200,
                Map.of(
                    "success", true,
                    "count", users.size(),
                    "data", users
                )
            );
        }

        Response remove(Request request) {

            int id = parseId(request.params().get("id"));

            service.remove(id);

            return Response.json(
                200,
                Map.of(
                    "success", true,
                    "message", "User deleted"
                )
            );
        }

        private static int parseId(String value) {

            try {

                int id = Integer.parseInt(value);

                if (id <= 0) {
                    throw new NumberFormatException();
                }

                return id;

            } catch (NumberFormatException exception) {

                throw new ValidationException(
                    "User ID must be a positive integer"
                );
            }
        }
    }

    // ---------------------------------------------------
    // Route Registry
    // ---------------------------------------------------

    record Route(
        HttpMethod method,
        String path,
        java.util.regex.Pattern pattern,
        List<String> parameters,
        java.util.function.Function<Request, Response> handler
    ) {}

    static final class Router {

        private final List<Route> routes =
            new ArrayList<>();

        void add(
            HttpMethod method,
            String path,
            java.util.function.Function<Request, Response> handler
        ) {

            String[] segments = path.split("/");

            List<String> parameterNames = new ArrayList<>();

            StringBuilder expression = new StringBuilder("^");

            for (String segment : segments) {

                if (segment.isEmpty()) {
                    continue;
                }

                expression.append("/");

                if (segment.startsWith(":")) {

                    String name = segment.substring(1);

                    if (!name.matches("[A-Za-z][A-Za-z0-9_]*") ||
                        parameterNames.contains(name)) {

                        throw new IllegalArgumentException(
                            "Invalid or duplicate route parameter"
                        );
                    }

                    parameterNames.add(name);

                    expression.append("([^/]+)");

                } else {

                    expression.append(
                        java.util.regex.Pattern.quote(segment)
                    );
                }
            }

            expression.append("/?$");

            routes.add(new Route(
                method,
                path,
                java.util.regex.Pattern.compile(expression.toString()),
                List.copyOf(parameterNames),
                handler
            ));
        }

        Response dispatch(Request request) {

            for (Route route : routes) {

                if (route.method() != request.method()) {
                    continue;
                }

                var matcher = route.pattern().matcher(
                    request.path()
                );

                if (!matcher.matches()) {
                    continue;
                }

                for (int i = 0;
                     i < route.parameters().size();
                     i++) {

                    request.params().put(
                        route.parameters().get(i),
                        matcher.group(i + 1)
                    );
                }

                return route.handler().apply(request);
            }

            throw new ResourceNotFoundException(
                "Route not found"
            );
        }
    }

    // ---------------------------------------------------
    // Application Composition
    // ---------------------------------------------------

    static final class Application {

        private final Router router = new Router();

        private final List<Middleware> middleware =
            new ArrayList<>();

        private final UserRepository repository =
            new InMemoryUserRepository();

        private final UserController controller =
            new UserController(
                new UserService(repository)
            );

        Application() {

            router.add(
                HttpMethod.GET,
                "/api/users",
                controller::list
            );

            router.add(
                HttpMethod.POST,
                "/api/users",
                controller::create
            );

            router.add(
                HttpMethod.GET,
                "/api/users/:id",
                controller::get
            );

            router.add(
                HttpMethod.DELETE,
                "/api/users/:id",
                controller::remove
            );

            router.add(
                HttpMethod.GET,
                "/admin/dashboard",
                request -> Response.json(
                    200,
                    Map.of(
                        "success", true,
                        "message", "Administrator access granted"
                    )
                )
            );

            use(new RequestIdMiddleware());
            use(new SecurityMiddleware());

            use(new AuthenticationMiddleware(
                "demo-admin-token"
            ));
        }

        void use(Middleware component) {
            middleware.add(component);
        }

        private Response execute(
            Request request,
            int index
        ) {

            if (index >= middleware.size()) {
                return router.dispatch(request);
            }

            Middleware current = middleware.get(index);

            return current.handle(
                request,
                () -> execute(request, index + 1)
            );
        }

        Response handle(Request request) {

            request.state = RequestState.PROCESSING;

            try {

                Response response = execute(request, 0);

                request.state = RequestState.COMPLETED;

                return response;

            } catch (HttpException exception) {

                request.state = RequestState.FAILED;

                return errorResponse(
                    request,
                    exception.statusCode(),
                    exception.code(),
                    exception.getMessage()
                );

            } catch (Exception exception) {

                request.state = RequestState.FAILED;

                System.err.println(
                    "Unhandled request error: " +
                    exception.getMessage()
                );

                return errorResponse(
                    request,
                    500,
                    "INTERNAL_ERROR",
                    "Internal server error"
                );
            }
        }

        private Response errorResponse(
            Request request,
            int status,
            String code,
            String message
        ) {

            return new Response(
                status,
                Map.of(
                    "Content-Type", "application/json",
                    "X-Request-ID", request.requestId()
                ),
                new ApiError(
                    code,
                    message,
                    request.requestId()
                )
            );
        }
    }

    // ---------------------------------------------------
    // Integration Tests
    // ---------------------------------------------------

    private static void test(
        Application application,
        HttpMethod method,
        String path,
        Map<String, String> body,
        Map<String, String> headers,
        int expectedStatus
    ) {

        Request request = new Request(
            method,
            path,
            headers,
            body,
            java.util.UUID.randomUUID().toString()
        );

        Response response = application.handle(request);

        if (response.statusCode() != expectedStatus) {

            throw new AssertionError(
                "Expected " + expectedStatus +
                " but received " + response.statusCode()
            );
        }

        System.out.println(
            method + " " + path +
            " -> " + response.statusCode() +
            " | " + response.body()
        );
    }

    public static void main(String[] args) {

        Application application = new Application();

        System.out.println(
            "ENTERPRISE EXPRESS-STYLE HTTP PIPELINE\n"
        );

        test(
            application,
            HttpMethod.POST,
            "/api/users",
            Map.of(
                "name", "Atul Pandey",
                "email", "atul@example.com"
            ),
            Map.of(),
            201
        );

        test(
            application,
            HttpMethod.GET,
            "/api/users",
            Map.of(),
            Map.of(),
            200
        );

        test(
            application,
            HttpMethod.GET,
            "/api/users/1",
            Map.of(),
            Map.of(),
            200
        );

        test(
            application,
            HttpMethod.POST,
            "/api/users",
            Map.of(
                "name", "",
                "email", "invalid"
            ),
            Map.of(),
            400
        );

        test(
            application,
            HttpMethod.GET,
            "/api/users/999",
            Map.of(),
            Map.of(),
            404
        );

        test(
            application,
            HttpMethod.GET,
            "/admin/dashboard",
            Map.of(),
            Map.of(),
            401
        );

        test(
            application,
            HttpMethod.GET,
            "/admin/dashboard",
            Map.of(),
            Map.of(
                "Authorization",
                "Bearer demo-admin-token"
            ),
            200
        );

        test(
            application,
            HttpMethod.DELETE,
            "/api/users/1",
            Map.of(),
            Map.of(),
            200
        );

        test(
            application,
            HttpMethod.DELETE,
            "/api/users/1",
            Map.of(),
            Map.of(),
            404
        );

        System.out.println(
            "\nAll enterprise integration tests passed."
        );
    }
}
