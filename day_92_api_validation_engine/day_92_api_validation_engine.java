import java.net.URI;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * Enterprise API Validation and Request Governance Engine.
 *
 * Java 17
 * No third-party dependencies.
 *
 * Features:
 * - Immutable request schemas
 * - Typed field definitions
 * - Sanitization policies
 * - Cross-field validation
 * - Structured HTTP errors
 * - Asynchronous repository simulation
 * - Request lifecycle management
 * - Duplicate detection
 */

public class ApiValidation {

    // ========================================================
    // 1. DOMAIN ENUMS
    // ========================================================

    enum ErrorCode {
        REQUIRED,
        INVALID_TYPE,
        INVALID_FORMAT,
        OUT_OF_RANGE,
        UNKNOWN_FIELD,
        INVALID_ENUM,
        DUPLICATE_VALUE,
        VALIDATION_FAILED,
        MALFORMED_JSON,
        INTERNAL_ERROR
    }

    enum RequestState {
        RECEIVED,
        VALIDATING,
        VALIDATED,
        REJECTED,
        PERSISTED
    }

    enum FieldType {
        STRING,
        INTEGER,
        NUMBER,
        BOOLEAN
    }

    // ========================================================
    // 2. DOMAIN EXCEPTIONS
    // ========================================================

    static class ValidationException extends RuntimeException {

        private final ErrorCode code;
        private final String field;

        ValidationException(
                String field,
                ErrorCode code,
                String message) {

            super(message);

            this.field = field;
            this.code = code;
        }

        ErrorCode code() {
            return code;
        }

        String field() {
            return field;
        }
    }

    static class APIException extends RuntimeException {

        private final int httpStatus;
        private final ErrorCode code;

        APIException(
                int httpStatus,
                ErrorCode code,
                String message) {

            super(message);

            this.httpStatus = httpStatus;
            this.code = code;
        }

        int httpStatus() {
            return httpStatus;
        }

        ErrorCode code() {
            return code;
        }
    }

    // ========================================================
    // 3. IMMUTABLE DOMAIN RECORDS
    // ========================================================

    record ValidationIssue(
            String field,
            ErrorCode code,
            String message) {

        ValidationIssue {
            Objects.requireNonNull(field);
            Objects.requireNonNull(code);
            Objects.requireNonNull(message);
        }
    }

    record FieldSchema(
            String name,
            FieldType type,
            boolean required,
            boolean nullable,
            int minimumLength,
            int maximumLength,
            double minimum,
            double maximum,
            Set<String> allowedValues,
            Pattern pattern) {

        FieldSchema {

            Objects.requireNonNull(name);
            Objects.requireNonNull(type);

            if (minimumLength < 0 ||
                    maximumLength < minimumLength) {
                throw new IllegalArgumentException(
                        "Invalid string length constraints.");
            }

            if (minimum > maximum) {
                throw new IllegalArgumentException(
                        "Invalid numeric constraints.");
            }

            allowedValues = Set.copyOf(allowedValues);
        }
    }

    record ValidationResult(
            boolean valid,
            Map<String, Object> data,
            List<ValidationIssue> errors) {

        ValidationResult {
            data = Collections.unmodifiableMap(
                    new HashMap<>(data));

            errors = List.copyOf(errors);
        }
    }

    record APIResponse(
            int status,
            String requestId,
            Map<String, Object> body) {

        APIResponse {
            body = Collections.unmodifiableMap(
                    new HashMap<>(body));
        }
    }

    record User(
            UUID id,
            String username,
            String email,
            int age,
            String role,
            Instant createdAt) {
    }

    // ========================================================
    // 4. SANITIZATION POLICIES
    // ========================================================

    interface SanitizationPolicy {
        Object sanitize(Object value);
    }

    static final class Sanitizers {

        private static final Pattern USERNAME =
                Pattern.compile("[a-z0-9_]{3,30}");

        private static final Pattern EMAIL =
                Pattern.compile(
                        "[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+"
                        + "@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+"
                );

        private static final Pattern HTML =
                Pattern.compile("<[^>]*>");

        static String normalize(String value) {
            return java.text.Normalizer.normalize(
                    value,
                    java.text.Normalizer.Form.NFKC
            )
                    .replaceAll(
                            "[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]",
                            ""
                    )
                    .trim();
        }

        static Object username(Object input) {

            String value = normalize((String) input)
                    .toLowerCase();

            if (!USERNAME.matcher(value).matches()) {
                throw new IllegalArgumentException(
                        "Username must contain 3-30 valid characters.");
            }

            return value;
        }

        static Object email(Object input) {

            String value = normalize((String) input)
                    .toLowerCase();

            if (value.length() > 254 ||
                    !EMAIL.matcher(value).matches()) {

                throw new IllegalArgumentException(
                        "Invalid email address.");
            }

            return value;
        }

        static Object httpsURL(Object input) {

            String value = normalize((String) input);

            try {
                URI uri = URI.create(value);

                if (!"https".equalsIgnoreCase(uri.getScheme()) ||
                        uri.getHost() == null ||
                        uri.getUserInfo() != null) {

                    throw new IllegalArgumentException(
                            "Only credential-free HTTPS URLs are accepted.");
                }

                return value;

            } catch (IllegalArgumentException exception) {
                throw new IllegalArgumentException("Invalid HTTPS URL.");
            }
        }

        static Object plainText(Object input) {

            String value = normalize((String) input);

            if (HTML.matcher(value).find()) {
                throw new IllegalArgumentException(
                        "HTML markup is not permitted.");
            }

            return value;
        }
    }

    // ========================================================
    // 5. SCHEMA DEFINITION
    // ========================================================

    static final class RequestSchema {

        private final String name;
        private final Map<String, FieldSchema> fields;
        private final Map<String, SanitizationPolicy> sanitizers;
        private final boolean rejectUnknown;

        RequestSchema(
                String name,
                Map<String, FieldSchema> fields,
                Map<String, SanitizationPolicy> sanitizers,
                boolean rejectUnknown) {

            this.name = Objects.requireNonNull(name);

            if (fields.isEmpty()) {
                throw new IllegalArgumentException(
                        "Schema must contain fields.");
            }

            this.fields = Collections.unmodifiableMap(
                    new HashMap<>(fields));

            this.sanitizers = Collections.unmodifiableMap(
                    new HashMap<>(sanitizers));

            this.rejectUnknown = rejectUnknown;
        }

        String name() {
            return name;
        }

        Map<String, FieldSchema> fields() {
            return fields;
        }

        Map<String, SanitizationPolicy> sanitizers() {
            return sanitizers;
        }

        boolean rejectUnknown() {
            return rejectUnknown;
        }
    }

    // ========================================================
    // 6. TYPE VALIDATION
    // ========================================================

    static final class TypeValidator {

        static boolean matches(
                Object value,
                FieldType expected) {

            return switch (expected) {
                case STRING -> value instanceof String;

                case INTEGER -> value instanceof Integer ||
                        value instanceof Long;

                case NUMBER -> value instanceof Number &&
                        !(value instanceof Boolean);

                case BOOLEAN -> value instanceof Boolean;
            };
        }
    }

    // ========================================================
    // 7. VALIDATION SERVICE
    // ========================================================

    static final class ValidationService {

        ValidationResult validate(
                Map<String, Object> payload,
                RequestSchema schema) {

            Objects.requireNonNull(payload);
            Objects.requireNonNull(schema);

            List<ValidationIssue> errors = new ArrayList<>();
            Map<String, Object> normalized = new HashMap<>();

            if (schema.rejectUnknown()) {

                for (String key : payload.keySet()) {

                    if (!schema.fields().containsKey(key)) {
                        errors.add(new ValidationIssue(
                                key,
                                ErrorCode.UNKNOWN_FIELD,
                                "Field is not permitted."
                        ));
                    }
                }
            }

            for (FieldSchema field : schema.fields().values()) {

                String name = field.name();

                if (!payload.containsKey(name)) {

                    if (field.required()) {
                        errors.add(new ValidationIssue(
                                name,
                                ErrorCode.REQUIRED,
                                "Required field is missing."
                        ));
                    }

                    continue;
                }

                Object value = payload.get(name);

                if (value == null) {

                    if (field.nullable()) {
                        normalized.put(name, null);
                    } else {
                        errors.add(new ValidationIssue(
                                name,
                                ErrorCode.INVALID_TYPE,
                                "Null is not permitted."
                        ));
                    }

                    continue;
                }

                if (!TypeValidator.matches(value, field.type())) {

                    errors.add(new ValidationIssue(
                            name,
                            ErrorCode.INVALID_TYPE,
                            "Value has an incorrect type."
                    ));

                    continue;
                }

                try {

                    SanitizationPolicy policy =
                            schema.sanitizers().get(name);

                    if (policy != null) {
                        value = policy.sanitize(value);
                    }

                    if (value instanceof String string) {

                        if (string.length() < field.minimumLength() ||
                                string.length() > field.maximumLength()) {

                            throw new ValidationException(
                                    name,
                                    ErrorCode.OUT_OF_RANGE,
                                    "String length is outside permitted limits."
                            );
                        }

                        if (field.pattern() != null &&
                                !field.pattern().matcher(string).matches()) {

                            throw new ValidationException(
                                    name,
                                    ErrorCode.INVALID_FORMAT,
                                    "String does not match required format."
                            );
                        }
                    }

                    if (value instanceof Number number) {

                        double numeric = number.doubleValue();

                        if (!Double.isFinite(numeric) ||
                                numeric < field.minimum() ||
                                numeric > field.maximum()) {

                            throw new ValidationException(
                                    name,
                                    ErrorCode.OUT_OF_RANGE,
                                    "Numeric value is outside permitted limits."
                            );
                        }
                    }

                    if (!field.allowedValues().isEmpty() &&
                            !field.allowedValues().contains(value.toString())) {

                        throw new ValidationException(
                                name,
                                ErrorCode.INVALID_ENUM,
                                "Value is not permitted."
                        );
                    }

                    normalized.put(name, value);

                } catch (ValidationException exception) {

                    errors.add(new ValidationIssue(
                            exception.field(),
                            exception.code(),
                            exception.getMessage()
                    ));

                } catch (IllegalArgumentException exception) {

                    errors.add(new ValidationIssue(
                            name,
                            ErrorCode.INVALID_FORMAT,
                            exception.getMessage()
                    ));
                }
            }

            return new ValidationResult(
                    errors.isEmpty(),
                    errors.isEmpty() ? normalized : Map.of(),
                    errors
            );
        }
    }

    // ========================================================
    // 8. ENTERPRISE USER SCHEMA
    // ========================================================

    static RequestSchema buildUserSchema() {

        Map<String, FieldSchema> fields = new HashMap<>();

        fields.put(
                "username",
                new FieldSchema(
                        "username",
                        FieldType.STRING,
                        true,
                        false,
                        3,
                        30,
                        Double.NEGATIVE_INFINITY,
                        Double.POSITIVE_INFINITY,
                        Set.of(),
                        null
                )
        );

        fields.put(
                "email",
                new FieldSchema(
                        "email",
                        FieldType.STRING,
                        true,
                        false,
                        5,
                        254,
                        Double.NEGATIVE_INFINITY,
                        Double.POSITIVE_INFINITY,
                        Set.of(),
                        Sanitizers.EMAIL
                )
        );

        fields.put(
                "age",
                new FieldSchema(
                        "age",
                        FieldType.INTEGER,
                        true,
                        false,
                        0,
                        0,
                        18,
                        120,
                        Set.of(),
                        null
                )
        );

        fields.put(
                "role",
                new FieldSchema(
                        "role",
                        FieldType.STRING,
                        true,
                        false,
                        1,
                        20,
                        Double.NEGATIVE_INFINITY,
                        Double.POSITIVE_INFINITY,
                        Set.of("user", "editor", "admin"),
                        null
                )
        );

        fields.put(
                "website",
                new FieldSchema(
                        "website",
                        FieldType.STRING,
                        false,
                        false,
                        1,
                        2048,
                        Double.NEGATIVE_INFINITY,
                        Double.POSITIVE_INFINITY,
                        Set.of(),
                        null
                )
        );

        fields.put(
                "bio",
                new FieldSchema(
                        "bio",
                        FieldType.STRING,
                        false,
                        false,
                        0,
                        500,
                        Double.NEGATIVE_INFINITY,
                        Double.POSITIVE_INFINITY,
                        Set.of(),
                        null
                )
        );

        Map<String, SanitizationPolicy> policies = new HashMap<>();

        policies.put("username", Sanitizers::username);
        policies.put("email", Sanitizers::email);
        policies.put("website", Sanitizers::httpsURL);
        policies.put("bio", Sanitizers::plainText);

        return new RequestSchema(
                "CreateUser",
                fields,
                policies,
                true
        );
    }

    // ========================================================
    // 9. REQUEST STATE MANAGEMENT
    // ========================================================

    static final class RequestLifecycle {

        private RequestState state = RequestState.RECEIVED;

        private static final Map<RequestState, Set<RequestState>>
                TRANSITIONS = Map.of(
                RequestState.RECEIVED,
                Set.of(RequestState.VALIDATING),

                RequestState.VALIDATING,
                Set.of(RequestState.VALIDATED, RequestState.REJECTED),

                RequestState.VALIDATED,
                Set.of(RequestState.PERSISTED, RequestState.REJECTED),

                RequestState.PERSISTED,
                Set.of(),

                RequestState.REJECTED,
                Set.of()
        );

        void transition(RequestState next) {

            if (!TRANSITIONS.get(state).contains(next)) {
                throw new IllegalStateException(
                        "Invalid transition: " + state + " -> " + next);
            }

            state = next;
        }

        RequestState state() {
            return state;
        }
    }

    // ========================================================
    // 10. USER REPOSITORY
    // ========================================================

    static final class UserRepository {

        private final Map<String, User> usersByEmail =
                new HashMap<>();

        synchronized User save(Map<String, Object> data) {

            String email = (String) data.get("email");

            if (usersByEmail.containsKey(email)) {
                throw new APIException(
                        409,
                        ErrorCode.DUPLICATE_VALUE,
                        "Email address already exists."
                );
            }

            User user = new User(
                    UUID.randomUUID(),
                    (String) data.get("username"),
                    email,
                    ((Number) data.get("age")).intValue(),
                    (String) data.get("role"),
                    Instant.now()
            );

            usersByEmail.put(email, user);

            return user;
        }

        synchronized int count() {
            return usersByEmail.size();
        }
    }

    // ========================================================
    // 11. CROSS-FIELD POLICY
    // ========================================================

    static List<ValidationIssue> validatePassword(
            String password,
            String confirmation) {

        List<ValidationIssue> errors = new ArrayList<>();

        if (password == null || confirmation == null) {
            errors.add(new ValidationIssue(
                    "password",
                    ErrorCode.INVALID_TYPE,
                    "Password fields cannot be null."
            ));

            return errors;
        }

        if (password.length() < 12) {
            errors.add(new ValidationIssue(
                    "password",
                    ErrorCode.OUT_OF_RANGE,
                    "Password must contain at least 12 characters."
            ));
        }

        if (!password.equals(confirmation)) {
            errors.add(new ValidationIssue(
                    "confirmPassword",
                    ErrorCode.VALIDATION_FAILED,
                    "Password confirmation does not match."
            ));
        }

        return errors;
    }

    // ========================================================
    // 12. API APPLICATION SERVICE
    // ========================================================

    static final class APIService {

        private final ValidationService validator =
                new ValidationService();

        private final UserRepository repository =
                new UserRepository();

        private final RequestSchema schema =
                buildUserSchema();

        APIResponse createUser(
                Map<String, Object> payload) {

            String requestId = UUID.randomUUID().toString();

            RequestLifecycle lifecycle = new RequestLifecycle();

            try {

                lifecycle.transition(RequestState.VALIDATING);

                ValidationResult result =
                        validator.validate(payload, schema);

                if (!result.valid()) {

                    lifecycle.transition(RequestState.REJECTED);

                    return new APIResponse(
                            422,
                            requestId,
                            Map.of(
                                    "success", false,
                                    "error", Map.of(
                                            "code", "VALIDATION_FAILED",
                                            "message", "Request validation failed.",
                                            "details", result.errors()
                                    )
                            )
                    );
                }

                lifecycle.transition(RequestState.VALIDATED);

                User user = repository.save(result.data());

                lifecycle.transition(RequestState.PERSISTED);

                return new APIResponse(
                        201,
                        requestId,
                        Map.of(
                                "success", true,
                                "data", user
                        )
                );

            } catch (APIException exception) {

                if (lifecycle.state() == RequestState.VALIDATED) {
                    lifecycle.transition(RequestState.REJECTED);
                }

                return new APIResponse(
                        exception.httpStatus(),
                        requestId,
                        Map.of(
                                "success", false,
                                "error", Map.of(
                                        "code", exception.code(),
                                        "message", exception.getMessage()
                                )
                        )
                );

            } catch (RuntimeException exception) {

                if (lifecycle.state() == RequestState.VALIDATED) {
                    lifecycle.transition(RequestState.REJECTED);
                }

                return new APIResponse(
                        500,
                        requestId,
                        Map.of(
                                "success", false,
                                "error", Map.of(
                                        "code", ErrorCode.INTERNAL_ERROR,
                                        "message", "An internal error occurred."
                                )
                        )
                );
            }
        }

        int userCount() {
            return repository.count();
        }
    }

    // ========================================================
    // 13. EXECUTABLE TESTS
    // ========================================================

    static void runTests() {

        APIService service = new APIService();

        Map<String, Object> valid = Map.of(
                "username", "Atul_Dev",
                "email", "ATUL@example.com",
                "age", 33,
                "role", "user"
        );

        APIResponse success = service.createUser(valid);

        if (success.status() != 201) {
            throw new AssertionError("Valid request rejected.");
        }

        Map<String, Object> invalid = Map.of(
                "username", "ab",
                "email", "invalid",
                "age", 15,
                "role", "root",
                "isAdmin", true
        );

        APIResponse failure = service.createUser(invalid);

        if (failure.status() != 422) {
            throw new AssertionError("Invalid request accepted.");
        }

        APIResponse duplicate = service.createUser(valid);

        if (duplicate.status() != 409) {
            throw new AssertionError("Duplicate email was accepted.");
        }

        Map<String, Object> wrongType = Map.of(
                "username", "valid_user",
                "email", "valid@example.com",
                "age", true,
                "role", "user"
        );

        if (service.createUser(wrongType).status() != 422) {
            throw new AssertionError("Boolean incorrectly passed integer validation.");
        }

        List<ValidationIssue> passwordErrors =
                validatePassword("weak", "different");

        if (passwordErrors.size() != 2) {
            throw new AssertionError("Cross-field validation failed.");
        }

        RequestLifecycle lifecycle = new RequestLifecycle();

        lifecycle.transition(RequestState.VALIDATING);
        lifecycle.transition(RequestState.REJECTED);

        if (lifecycle.state() != RequestState.REJECTED) {
            throw new AssertionError("Lifecycle state incorrect.");
        }

        System.out.println("All Java 17 API validation tests passed.");
    }

    // ========================================================
    // 14. APPLICATION ENTRY POINT
    // ========================================================

    public static void main(String[] args) {

        runTests();

        APIService service = new APIService();

        Map<String, Object> request = Map.of(
                "username", "Atul_Dev",
                "email", "atul@example.com",
                "age", 33,
                "role", "user",
                "bio", "Enterprise application developer"
        );

        APIResponse response = service.createUser(request);

        System.out.println("\nHTTP " + response.status());
        System.out.println("Request ID: " + response.requestId());
        System.out.println("Response: " + response.body());

        Map<String, Object> invalid = Map.of(
                "username", "ab",
                "email", "invalid",
                "age", 15,
                "role", "root"
        );

        APIResponse rejected = service.createUser(invalid);

        System.out.println("\nHTTP " + rejected.status());
        System.out.println("Response: " + rejected.body());
    }
}
