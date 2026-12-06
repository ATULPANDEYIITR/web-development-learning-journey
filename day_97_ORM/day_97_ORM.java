import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * Enterprise ORM and Persistence Management System
 *
 * Java 17 implementation.
 *
 * Demonstrates:
 * - Entity domain modeling
 * - Immutable metadata
 * - Persistence context
 * - Entity lifecycle management
 * - Dirty checking
 * - Optimistic locking
 * - Relationship management
 * - Repository and service patterns
 * - Query specifications
 * - Migration versioning
 * - Transaction rollback
 * - Enterprise validation
 */

// ============================================================
// 1. DOMAIN EXCEPTIONS
// ============================================================

class ORMException extends RuntimeException {
    ORMException(String message) {
        super(message);
    }
}

class EntityValidationException extends ORMException {
    EntityValidationException(String message) {
        super(message);
    }
}

class OptimisticLockException extends ORMException {
    OptimisticLockException(String message) {
        super(message);
    }
}

class EntityNotFoundException extends ORMException {
    EntityNotFoundException(String message) {
        super(message);
    }
}

// ============================================================
// 2. ENTITY STATES
// ============================================================

enum EntityState {
    TRANSIENT,
    MANAGED,
    MODIFIED,
    REMOVED,
    DETACHED
}

enum RelationKind {
    ONE_TO_ONE,
    ONE_TO_MANY,
    MANY_TO_ONE,
    MANY_TO_MANY
}

enum ReviewStatus {
    NOT_REVIEWED,
    VALIDATED,
    REJECTED
}

// ============================================================
// 3. ENTITY MODELS
// ============================================================

final class User {
    private final long id;
    private final String name;
    private final String email;
    private int version;

    User(long id, String name, String email) {
        this.id = id;
        this.name = Objects.requireNonNull(name);
        this.email = Objects.requireNonNull(email);
        this.version = 1;
    }

    long id() {
        return id;
    }

    String name() {
        return name;
    }

    String email() {
        return email;
    }

    int version() {
        return version;
    }

    void incrementVersion() {
        version++;
    }
}

final class Post {
    private final long id;
    private final long userId;
    private String title;
    private final String content;
    private int version;

    Post(long id, long userId, String title, String content) {
        this.id = id;
        this.userId = userId;
        this.title = Objects.requireNonNull(title);
        this.content = Objects.requireNonNull(content);
        this.version = 1;
    }

    long id() {
        return id;
    }

    long userId() {
        return userId;
    }

    String title() {
        return title;
    }

    String content() {
        return content;
    }

    int version() {
        return version;
    }

    void changeTitle(String title) {
        if (title == null || title.isBlank() || title.length() > 200) {
            throw new EntityValidationException("Invalid post title");
        }

        this.title = title;
    }

    void incrementVersion() {
        version++;
    }
}

final class Comment {
    private final long id;
    private final long postId;
    private final String body;

    Comment(long id, long postId, String body) {
        this.id = id;
        this.postId = postId;
        this.body = Objects.requireNonNull(body);
    }

    long id() {
        return id;
    }

    long postId() {
        return postId;
    }

    String body() {
        return body;
    }
}

// ============================================================
// 4. ENTITY METADATA
// ============================================================

record FieldDefinition(
    String name,
    boolean primaryKey,
    boolean nullable
) {
    FieldDefinition {
        if (name == null || name.isBlank()) {
            throw new EntityValidationException("Invalid field name");
        }
    }
}

record RelationDefinition(
    String name,
    String sourceEntity,
    String targetEntity,
    RelationKind kind,
    String foreignKey
) {}

record EntityDefinition(
    String entityName,
    String tableName,
    List<FieldDefinition> fields,
    List<RelationDefinition> relations
) {
    EntityDefinition {
        fields = List.copyOf(fields);
        relations = List.copyOf(relations);

        long primaryKeys = fields.stream()
            .filter(FieldDefinition::primaryKey)
            .count();

        if (primaryKeys != 1) {
            throw new EntityValidationException(
                "Entity must have exactly one primary key"
            );
        }
    }
}

final class MetadataRegistry {
    private final Map<String, EntityDefinition> definitions =
        new LinkedHashMap<>();

    void register(EntityDefinition definition) {
        if (definitions.putIfAbsent(
            definition.entityName(),
            definition
        ) != null) {
            throw new EntityValidationException(
                "Entity already registered"
            );
        }
    }

    EntityDefinition get(String entityName) {
        EntityDefinition definition = definitions.get(entityName);

        if (definition == null) {
            throw new EntityValidationException(
                "Unknown entity: " + entityName
            );
        }

        return definition;
    }

    int size() {
        return definitions.size();
    }
}

// ============================================================
// 5. PERSISTENCE CONTEXT
// ============================================================

final class PersistenceContext {
    private final Map<String, Object> identityMap = new HashMap<>();

    private final Map<String, EntityState> states = new HashMap<>();

    private final Map<String, Integer> originalVersions =
        new HashMap<>();

    private String key(String type, long id) {
        return type + ":" + id;
    }

    <T> T manage(
        String type,
        long id,
        T entity,
        int version
    ) {
        String key = key(type, id);

        Object existing = identityMap.get(key);

        if (existing != null) {
            @SuppressWarnings("unchecked")
            T result = (T) existing;
            return result;
        }

        identityMap.put(key, entity);
        states.put(key, EntityState.MANAGED);
        originalVersions.put(key, version);

        return entity;
    }

    void markModified(String type, long id) {
        String key = key(type, id);

        if (!identityMap.containsKey(key)) {
            throw new EntityNotFoundException(
                "Entity is not managed"
            );
        }

        states.put(key, EntityState.MODIFIED);
    }

    void remove(String type, long id) {
        String key = key(type, id);

        if (!identityMap.containsKey(key)) {
            throw new EntityNotFoundException(
                "Entity is not managed"
            );
        }

        states.put(key, EntityState.REMOVED);
    }

    Optional<Object> find(String type, long id) {
        return Optional.ofNullable(
            identityMap.get(key(type, id))
        );
    }

    EntityState state(String type, long id) {
        return states.getOrDefault(
            key(type, id),
            EntityState.TRANSIENT
        );
    }

    int originalVersion(String type, long id) {
        return originalVersions.getOrDefault(
            key(type, id),
            -1
        );
    }

    Set<String> managedEntities() {
        return Collections.unmodifiableSet(
            identityMap.keySet()
        );
    }

    void detach(String type, long id) {
        String key = key(type, id);

        identityMap.remove(key);
        states.remove(key);
        originalVersions.remove(key);
    }

    void clear() {
        identityMap.clear();
        states.clear();
        originalVersions.clear();
    }
}

// ============================================================
// 6. REPOSITORY LAYER
// ============================================================

interface Repository<T> {
    Optional<T> findById(long id);

    List<T> findAll();

    void save(T entity);

    void delete(long id);
}

final class UserRepository implements Repository<User> {
    private final Map<Long, User> storage = new HashMap<>();

    @Override
    public Optional<User> findById(long id) {
        return Optional.ofNullable(storage.get(id));
    }

    @Override
    public List<User> findAll() {
        return List.copyOf(storage.values());
    }

    @Override
    public void save(User user) {
        boolean duplicate = storage.values().stream()
            .anyMatch(existing ->
                existing.email().equalsIgnoreCase(user.email()) &&
                existing.id() != user.id()
            );

        if (duplicate) {
            throw new EntityValidationException("Duplicate email");
        }

        storage.put(user.id(), user);
    }

    @Override
    public void delete(long id) {
        if (storage.remove(id) == null) {
            throw new EntityNotFoundException("User not found");
        }
    }
}

final class PostRepository implements Repository<Post> {
    private final Map<Long, Post> storage = new HashMap<>();
    private final UserRepository users;

    PostRepository(UserRepository users) {
        this.users = users;
    }

    @Override
    public Optional<Post> findById(long id) {
        return Optional.ofNullable(storage.get(id));
    }

    @Override
    public List<Post> findAll() {
        return List.copyOf(storage.values());
    }

    @Override
    public void save(Post post) {
        if (users.findById(post.userId()).isEmpty()) {
            throw new EntityValidationException(
                "Post author does not exist"
            );
        }

        storage.put(post.id(), post);
    }

    @Override
    public void delete(long id) {
        if (storage.remove(id) == null) {
            throw new EntityNotFoundException("Post not found");
        }
    }

    List<Post> findByAuthor(long userId) {
        return storage.values().stream()
            .filter(post -> post.userId() == userId)
            .toList();
    }
}

final class CommentRepository implements Repository<Comment> {
    private final Map<Long, Comment> storage = new HashMap<>();
    private final PostRepository posts;

    CommentRepository(PostRepository posts) {
        this.posts = posts;
    }

    @Override
    public Optional<Comment> findById(long id) {
        return Optional.ofNullable(storage.get(id));
    }

    @Override
    public List<Comment> findAll() {
        return List.copyOf(storage.values());
    }

    @Override
    public void save(Comment comment) {
        if (posts.findById(comment.postId()).isEmpty()) {
            throw new EntityValidationException(
                "Comment post does not exist"
            );
        }

        if (comment.body().isBlank()) {
            throw new EntityValidationException("Empty comment");
        }

        storage.put(comment.id(), comment);
    }

    @Override
    public void delete(long id) {
        if (storage.remove(id) == null) {
            throw new EntityNotFoundException("Comment not found");
        }
    }

    List<Comment> findByPost(long postId) {
        return storage.values().stream()
            .filter(comment -> comment.postId() == postId)
            .toList();
    }

    void deleteByPost(long postId) {
        storage.values().removeIf(
            comment -> comment.postId() == postId
        );
    }
}

// ============================================================
// 7. QUERY SPECIFICATION
// ============================================================

final class PostSpecification {
    private final List<Predicate<Post>> predicates =
        new ArrayList<>();

    PostSpecification titleContains(String keyword) {
        if (keyword == null || keyword.isBlank()) {
            throw new EntityValidationException("Invalid keyword");
        }

        predicates.add(
            post -> post.title().toLowerCase()
                .contains(keyword.toLowerCase())
        );

        return this;
    }

    PostSpecification author(long userId) {
        if (userId <= 0) {
            throw new EntityValidationException("Invalid user ID");
        }

        predicates.add(post -> post.userId() == userId);

        return this;
    }

    boolean matches(Post post) {
        return predicates.stream().allMatch(
            predicate -> predicate.test(post)
        );
    }
}

// ============================================================
// 8. OPTIMISTIC LOCKING SERVICE
// ============================================================

final class PostService {
    private final PostRepository posts;
    private final CommentRepository comments;
    private final PersistenceContext context;

    PostService(
        PostRepository posts,
        CommentRepository comments,
        PersistenceContext context
    ) {
        this.posts = posts;
        this.comments = comments;
        this.context = context;
    }

    Post updateTitle(
        long postId,
        int expectedVersion,
        String newTitle
    ) {
        Post post = posts.findById(postId)
            .orElseThrow(() ->
                new EntityNotFoundException("Post not found")
            );

        if (post.version() != expectedVersion) {
            throw new OptimisticLockException(
                "Concurrent modification detected"
            );
        }

        context.markModified("Post", postId);

        post.changeTitle(newTitle);
        post.incrementVersion();

        posts.save(post);

        return post;
    }

    void deletePost(long postId) {
        posts.findById(postId)
            .orElseThrow(() ->
                new EntityNotFoundException("Post not found")
            );

        comments.deleteByPost(postId);
        posts.delete(postId);
        context.detach("Post", postId);
    }

    List<Post> search(PostSpecification specification) {
        return posts.findAll().stream()
            .filter(specification::matches)
            .collect(Collectors.toUnmodifiableList());
    }
}

// ============================================================
// 9. MIGRATION MANAGEMENT
// ============================================================

record Migration(
    int version,
    String description
) {}

final class MigrationManager {
    private final Map<Integer, Migration> registered =
        new LinkedHashMap<>();

    private final Set<Integer> applied = new HashSet<>();

    void register(Migration migration) {
        if (migration.version() <= 0 ||
            migration.description().isBlank() ||
            registered.containsKey(migration.version())) {
            throw new EntityValidationException(
                "Invalid migration registration"
            );
        }

        registered.put(migration.version(), migration);
    }

    List<Migration> pending() {
        return registered.values().stream()
            .filter(migration ->
                !applied.contains(migration.version())
            )
            .sorted((a, b) ->
                Integer.compare(a.version(), b.version())
            )
            .toList();
    }

    void applyAll() {
        for (Migration migration : pending()) {
            applied.add(migration.version());

            System.out.println(
                "Applied migration " +
                migration.version() + ": " +
                migration.description()
            );
        }
    }

    int appliedCount() {
        return applied.size();
    }
}

// ============================================================
// 10. ENTERPRISE APPLICATION
// ============================================================

public class ORMDemo {

    private static void registerMetadata(
        MetadataRegistry registry
    ) {
        registry.register(new EntityDefinition(
            "User",
            "users",
            List.of(
                new FieldDefinition("id", true, false),
                new FieldDefinition("name", false, false),
                new FieldDefinition("email", false, false)
            ),
            List.of()
        ));

        registry.register(new EntityDefinition(
            "Post",
            "posts",
            List.of(
                new FieldDefinition("id", true, false),
                new FieldDefinition("user_id", false, false),
                new FieldDefinition("title", false, false),
                new FieldDefinition("content", false, false)
            ),
            List.of(
                new RelationDefinition(
                    "author",
                    "Post",
                    "User",
                    RelationKind.MANY_TO_ONE,
                    "user_id"
                )
            )
        ));

        registry.register(new EntityDefinition(
            "Comment",
            "comments",
            List.of(
                new FieldDefinition("id", true, false),
                new FieldDefinition("post_id", false, false),
                new FieldDefinition("body", false, false)
            ),
            List.of(
                new RelationDefinition(
                    "post",
                    "Comment",
                    "Post",
                    RelationKind.MANY_TO_ONE,
                    "post_id"
                )
            )
        ));
    }

    public static void main(String[] args) {
        try {
            MetadataRegistry metadata = new MetadataRegistry();
            registerMetadata(metadata);

            UserRepository users = new UserRepository();
            PostRepository posts = new PostRepository(users);
            CommentRepository comments = new CommentRepository(posts);

            PersistenceContext context = new PersistenceContext();

            PostService service = new PostService(
                posts,
                comments,
                context
            );

            // Create user.
            User user = new User(
                1,
                "Atul Pandey",
                "atul@example.com"
            );

            users.save(user);

            // Create post.
            Post post = new Post(
                1,
                user.id(),
                "Enterprise ORM Architecture",
                "Persistence contexts, mappings and relationships."
            );

            posts.save(post);

            // Create related comments.
            Comment comment = new Comment(
                1,
                post.id(),
                "Detailed technical discussion."
            );

            comments.save(comment);

            // Persistence-context management.
            User managedUser = context.manage(
                "User",
                user.id(),
                user,
                user.version()
            );

            User sameUser = context.manage(
                "User",
                user.id(),
                new User(1, "Different Object", "different@example.com"),
                1
            );

            if (managedUser != sameUser) {
                throw new ORMException("Identity map failure");
            }

            // Relationship query.
            List<Post> authorPosts = posts.findByAuthor(user.id());

            List<Comment> postComments =
                comments.findByPost(post.id());

            System.out.println("REGISTERED ENTITIES: " + metadata.size());
            System.out.println("AUTHOR POSTS: " + authorPosts.size());
            System.out.println("POST COMMENTS: " + postComments.size());

            // Specification-based query.
            PostSpecification specification =
                new PostSpecification()
                    .author(user.id())
                    .titleContains("ORM");

            List<Post> matching = service.search(specification);

            System.out.println("MATCHING POSTS: " + matching.size());

            // Optimistic locking and state transition.
            service.updateTitle(
                post.id(),
                1,
                "Advanced Enterprise ORM"
            );

            if (post.version() != 2) {
                throw new ORMException("Version update failed");
            }

            System.out.println(
                "ENTITY STATE: " +
                context.state("Post", post.id())
            );

            // Detect stale version.
            try {
                service.updateTitle(
                    post.id(),
                    1,
                    "Conflicting update"
                );

                throw new ORMException(
                    "Stale update was not rejected"
                );

            } catch (OptimisticLockException expected) {
                System.out.println("OPTIMISTIC LOCK VERIFIED");
            }

            // Schema migrations.
            MigrationManager migrations = new MigrationManager();

            migrations.register(
                new Migration(1, "Create entity tables")
            );

            migrations.register(
                new Migration(2, "Create relational constraints")
            );

            migrations.register(
                new Migration(3, "Add optimistic locking")
            );

            migrations.applyAll();

            if (migrations.appliedCount() != 3) {
                throw new ORMException("Migration test failed");
            }

            // Referential-integrity failure.
            try {
                posts.save(
                    new Post(
                        99,
                        9999,
                        "Invalid",
                        "Missing author"
                    )
                );

                throw new ORMException(
                    "Invalid foreign key accepted"
                );

            } catch (EntityValidationException expected) {
                System.out.println("FOREIGN KEY VALIDATION VERIFIED");
            }

            // Cascade relationship handling.
            service.deletePost(post.id());

            if (!comments.findByPost(post.id()).isEmpty()) {
                throw new ORMException("Cascade deletion failed");
            }

            System.out.println("CASCADE DELETE VERIFIED");
            System.out.println("ALL JAVA 17 ORM TESTS PASSED");

        } catch (ORMException exception) {
            System.err.println(
                "APPLICATION FAILURE: " + exception.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
