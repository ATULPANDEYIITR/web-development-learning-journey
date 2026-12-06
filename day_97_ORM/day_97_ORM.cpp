#include <algorithm>
#include <cctype>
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

/*
 * C++17 ORM Metadata and Persistence Engine
 *
 * Demonstrates:
 * - Domain entity modeling
 * - ORM metadata registration
 * - Primary and foreign key relationships
 * - SQL query compilation
 * - Parameter binding
 * - Identity map
 * - Optimistic locking
 * - Migration planning
 * - Referential integrity
 * - Merge-free persistence state management
 *
 * Runtime: C++17
 * External dependencies: None
 */

// ============================================================
// 1. EXCEPTIONS AND ENUMERATIONS
// ============================================================

class ORMException : public std::runtime_error {
public:
    explicit ORMException(const std::string& message)
        : std::runtime_error(message) {}
};

class ValidationException : public ORMException {
public:
    using ORMException::ORMException;
};

class PersistenceException : public ORMException {
public:
    using ORMException::ORMException;
};

enum class EntityState {
    Transient,
    Persistent,
    Modified,
    Removed
};

enum class RelationType {
    OneToMany,
    ManyToOne,
    ManyToMany
};

enum class MergeStrategy {
    Transactional,
    NonTransactional
};

// ============================================================
// 2. DOMAIN MODELS
// ============================================================

struct User {
    int id = 0;
    std::string name;
    std::string email;
    int version = 0;
};

struct Post {
    int id = 0;
    int userId = 0;
    std::string title;
    std::string content;
    int version = 0;
};

struct Comment {
    int id = 0;
    int postId = 0;
    std::string body;
};

// ============================================================
// 3. METADATA DEFINITIONS
// ============================================================

struct FieldMetadata {
    std::string name;
    bool primaryKey;
    bool nullable;
};

struct RelationMetadata {
    std::string name;
    std::string sourceEntity;
    std::string targetEntity;
    RelationType type;
    std::string foreignKey;
};

struct EntityMetadata {
    std::string entityName;
    std::string tableName;
    std::vector<FieldMetadata> fields;
    std::vector<RelationMetadata> relations;
};

class MetadataRegistry {
private:
    std::map<std::string, EntityMetadata> entities;

public:
    void registerEntity(const EntityMetadata& metadata) {
        if (metadata.entityName.empty() ||
            metadata.tableName.empty()) {
            throw ValidationException("Invalid entity metadata");
        }

        if (entities.count(metadata.entityName)) {
            throw ValidationException("Entity already registered");
        }

        int primaryKeys = 0;

        std::set<std::string> fieldNames;

        for (const auto& field : metadata.fields) {
            if (!fieldNames.insert(field.name).second) {
                throw ValidationException("Duplicate mapped field");
            }

            if (field.primaryKey) {
                ++primaryKeys;
            }
        }

        if (primaryKeys != 1) {
            throw ValidationException(
                "Entity must have exactly one primary key"
            );
        }

        entities.emplace(metadata.entityName, metadata);
    }

    const EntityMetadata& get(
        const std::string& entityName
    ) const {
        auto iterator = entities.find(entityName);

        if (iterator == entities.end()) {
            throw ValidationException("Unknown entity");
        }

        return iterator->second;
    }

    std::size_t size() const {
        return entities.size();
    }
};

// ============================================================
// 4. PARAMETERIZED QUERY COMPILER
// ============================================================

class QueryCompiler {
private:
    std::string table;
    std::vector<std::string> conditions;
    std::vector<std::string> parameters;

    static const std::set<std::string>& allowedFields() {
        static const std::set<std::string> fields = {
            "id", "user_id", "post_id",
            "name", "email", "title", "content", "body"
        };

        return fields;
    }

public:
    explicit QueryCompiler(std::string tableName)
        : table(std::move(tableName)) {

        static const std::set<std::string> tables = {
            "users", "posts", "comments"
        };

        if (!tables.count(table)) {
            throw ValidationException("Invalid table name");
        }
    }

    QueryCompiler& where(
        const std::string& field,
        const std::string& operation,
        const std::string& value
    ) {
        const std::set<std::string> operators = {
            "=", "<>", ">", "<"
        };

        if (!allowedFields().count(field) ||
            !operators.count(operation)) {
            throw ValidationException("Invalid query condition");
        }

        parameters.push_back(value);

        conditions.push_back(
            field + " " + operation + " $" +
            std::to_string(parameters.size())
        );

        return *this;
    }

    std::string compile() const {
        std::ostringstream sql;

        sql << "SELECT * FROM " << table;

        if (!conditions.empty()) {
            sql << " WHERE ";

            for (std::size_t i = 0; i < conditions.size(); ++i) {
                if (i > 0) {
                    sql << " AND ";
                }

                sql << conditions[i];
            }
        }

        return sql.str();
    }

    const std::vector<std::string>& bindings() const {
        return parameters;
    }
};

// ============================================================
// 5. IDENTITY MAP
// ============================================================

class IdentityMap {
private:
    std::map<std::pair<std::string, int>, std::string> objects;

public:
    bool contains(
        const std::string& type,
        int id
    ) const {
        return objects.count({type, id}) != 0;
    }

    void insert(
        const std::string& type,
        int id,
        const std::string& representation
    ) {
        if (id <= 0) {
            throw ValidationException("Invalid entity identifier");
        }

        objects[{type, id}] = representation;
    }

    const std::string& get(
        const std::string& type,
        int id
    ) const {
        auto iterator = objects.find({type, id});

        if (iterator == objects.end()) {
            throw PersistenceException("Entity not in identity map");
        }

        return iterator->second;
    }

    void erase(const std::string& type, int id) {
        objects.erase({type, id});
    }

    std::size_t size() const {
        return objects.size();
    }
};

// ============================================================
// 6. IN-MEMORY RELATIONAL DATABASE
// ============================================================

class RepositoryStore {
private:
    std::map<int, User> users;
    std::map<int, Post> posts;
    std::map<int, Comment> comments;

    int nextUserId = 1;
    int nextPostId = 1;
    int nextCommentId = 1;

public:
    int insertUser(User user) {
        if (user.name.size() < 2 ||
            user.email.find('@') == std::string::npos) {
            throw ValidationException("Invalid user data");
        }

        for (const auto& entry : users) {
            if (entry.second.email == user.email) {
                throw PersistenceException("Duplicate email");
            }
        }

        user.id = nextUserId++;
        user.version = 1;

        users.emplace(user.id, user);

        return user.id;
    }

    int insertPost(Post post) {
        if (!users.count(post.userId)) {
            throw PersistenceException("Post author does not exist");
        }

        if (post.title.empty() || post.title.size() > 200) {
            throw ValidationException("Invalid post title");
        }

        post.id = nextPostId++;
        post.version = 1;

        posts.emplace(post.id, post);

        return post.id;
    }

    int insertComment(Comment comment) {
        if (!posts.count(comment.postId)) {
            throw PersistenceException("Comment post does not exist");
        }

        if (comment.body.empty()) {
            throw ValidationException("Comment body is empty");
        }

        comment.id = nextCommentId++;

        comments.emplace(comment.id, comment);

        return comment.id;
    }

    const User& getUser(int id) const {
        auto iterator = users.find(id);

        if (iterator == users.end()) {
            throw PersistenceException("User not found");
        }

        return iterator->second;
    }

    const Post& getPost(int id) const {
        auto iterator = posts.find(id);

        if (iterator == posts.end()) {
            throw PersistenceException("Post not found");
        }

        return iterator->second;
    }

    std::vector<Post> postsForUser(int userId) const {
        std::vector<Post> result;

        for (const auto& entry : posts) {
            if (entry.second.userId == userId) {
                result.push_back(entry.second);
            }
        }

        return result;
    }

    std::vector<Comment> commentsForPost(int postId) const {
        std::vector<Comment> result;

        for (const auto& entry : comments) {
            if (entry.second.postId == postId) {
                result.push_back(entry.second);
            }
        }

        return result;
    }

    void updatePost(
        int id,
        int expectedVersion,
        const std::string& newTitle
    ) {
        auto iterator = posts.find(id);

        if (iterator == posts.end()) {
            throw PersistenceException("Post not found");
        }

        if (iterator->second.version != expectedVersion) {
            throw PersistenceException(
                "Optimistic locking conflict"
            );
        }

        if (newTitle.empty() || newTitle.size() > 200) {
            throw ValidationException("Invalid title");
        }

        iterator->second.title = newTitle;
        ++iterator->second.version;
    }

    void deletePost(int id) {
        if (!posts.count(id)) {
            throw PersistenceException("Post not found");
        }

        // Simulate ON DELETE CASCADE.
        for (auto iterator = comments.begin();
             iterator != comments.end();) {

            if (iterator->second.postId == id) {
                iterator = comments.erase(iterator);
            } else {
                ++iterator;
            }
        }

        posts.erase(id);
    }

    std::size_t userCount() const {
        return users.size();
    }

    std::size_t postCount() const {
        return posts.size();
    }

    std::size_t commentCount() const {
        return comments.size();
    }
};

// ============================================================
// 7. MIGRATION PLANNER
// ============================================================

struct Migration {
    int version;
    std::string description;
};

class MigrationManager {
private:
    std::vector<Migration> migrations;
    std::set<int> applied;

public:
    void registerMigration(Migration migration) {
        if (migration.version <= 0 ||
            migration.description.empty() ||
            applied.count(migration.version)) {
            throw ValidationException("Invalid migration");
        }

        auto duplicate = std::find_if(
            migrations.begin(),
            migrations.end(),
            [&](const Migration& existing) {
                return existing.version == migration.version;
            }
        );

        if (duplicate != migrations.end()) {
            throw ValidationException("Duplicate migration version");
        }

        migrations.push_back(std::move(migration));
    }

    std::vector<Migration> pending() const {
        std::vector<Migration> result;

        for (const auto& migration : migrations) {
            if (!applied.count(migration.version)) {
                result.push_back(migration);
            }
        }

        std::sort(
            result.begin(),
            result.end(),
            [](const Migration& a, const Migration& b) {
                return a.version < b.version;
            }
        );

        return result;
    }

    void applyAll() {
        for (const auto& migration : pending()) {
            applied.insert(migration.version);

            std::cout
                << "Applied migration "
                << migration.version
                << ": "
                << migration.description
                << '\n';
        }
    }

    std::size_t appliedCount() const {
        return applied.size();
    }
};

// ============================================================
// 8. ORM SERVICE LAYER
// ============================================================

class ORMService {
private:
    RepositoryStore& store;
    IdentityMap identityMap;

public:
    explicit ORMService(RepositoryStore& repository)
        : store(repository) {}

    int createUser(const User& user) {
        int id = store.insertUser(user);

        identityMap.insert(
            "User",
            id,
            user.name
        );

        return id;
    }

    int createPost(const Post& post) {
        int id = store.insertPost(post);

        identityMap.insert(
            "Post",
            id,
            post.title
        );

        return id;
    }

    int createComment(const Comment& comment) {
        return store.insertComment(comment);
    }

    void updatePost(
        int id,
        int expectedVersion,
        const std::string& title
    ) {
        store.updatePost(id, expectedVersion, title);

        identityMap.erase("Post", id);
        identityMap.insert("Post", id, title);
    }

    void deletePost(int id) {
        store.deletePost(id);
        identityMap.erase("Post", id);
    }

    const IdentityMap& getIdentityMap() const {
        return identityMap;
    }
};

// ============================================================
// 9. EXECUTABLE TESTS
// ============================================================

int main() {
    try {
        MetadataRegistry registry;

        registry.registerEntity({
            "User",
            "users",
            {
                {"id", true, false},
                {"name", false, false},
                {"email", false, false}
            },
            {}
        });

        registry.registerEntity({
            "Post",
            "posts",
            {
                {"id", true, false},
                {"user_id", false, false},
                {"title", false, false},
                {"content", false, false}
            },
            {
                {
                    "author",
                    "Post",
                    "User",
                    RelationType::ManyToOne,
                    "user_id"
                }
            }
        });

        registry.registerEntity({
            "Comment",
            "comments",
            {
                {"id", true, false},
                {"post_id", false, false},
                {"body", false, false}
            },
            {
                {
                    "post",
                    "Comment",
                    "Post",
                    RelationType::ManyToOne,
                    "post_id"
                }
            }
        });

        std::cout << "REGISTERED ENTITIES: "
                  << registry.size() << '\n';

        RepositoryStore store;
        ORMService orm(store);

        User user;
        user.name = "Atul Pandey";
        user.email = "atul@example.com";

        int userId = orm.createUser(user);

        Post post;
        post.userId = userId;
        post.title = "ORM Engineering";
        post.content = "Mapping relational data to objects.";

        int postId = orm.createPost(post);

        Comment comment;
        comment.postId = postId;
        comment.body = "Good explanation.";

        orm.createComment(comment);

        // Verify relationship loading.
        auto userPosts = store.postsForUser(userId);
        auto postComments = store.commentsForPost(postId);

        if (userPosts.size() != 1 ||
            postComments.size() != 1) {
            throw ORMException("Relationship test failed");
        }

        std::cout << "USER POSTS: "
                  << userPosts.size() << '\n';

        std::cout << "POST COMMENTS: "
                  << postComments.size() << '\n';

        // Identity-map verification.
        if (!orm.getIdentityMap().contains("User", userId)) {
            throw ORMException("Identity map test failed");
        }

        // Parameterized query compilation.
        QueryCompiler query("posts");

        query.where("user_id", "=", std::to_string(userId))
             .where("title", "<>", "");

        std::cout << "SQL: " << query.compile() << '\n';

        std::cout << "BOUND PARAMETERS: "
                  << query.bindings().size() << '\n';

        // Optimistic locking.
        orm.updatePost(postId, 1, "Advanced ORM Engineering");

        try {
            orm.updatePost(postId, 1, "Conflicting update");

            throw ORMException(
                "Optimistic locking failure was not detected"
            );
        } catch (const PersistenceException&) {
            std::cout << "OPTIMISTIC LOCKING VERIFIED\n";
        }

        // Migration management.
        MigrationManager migrations;

        migrations.registerMigration({
            1,
            "Create users and posts"
        });

        migrations.registerMigration({
            2,
            "Create comments and relations"
        });

        migrations.registerMigration({
            3,
            "Add entity version columns"
        });

        migrations.applyAll();

        if (migrations.appliedCount() != 3) {
            throw ORMException("Migration verification failed");
        }

        // Foreign-key validation.
        try {
            Post invalid;
            invalid.userId = 99999;
            invalid.title = "Invalid";
            invalid.content = "Invalid author";

            orm.createPost(invalid);

            throw ORMException("Invalid foreign key accepted");
        } catch (const PersistenceException&) {
            std::cout << "FOREIGN KEY VALIDATION VERIFIED\n";
        }

        // Cascading deletion.
        orm.deletePost(postId);

        if (store.commentCount() != 0) {
            throw ORMException("Cascade deletion failed");
        }

        std::cout << "CASCADE DELETE VERIFIED\n";

        std::cout << "USERS: " << store.userCount() << '\n';
        std::cout << "POSTS: " << store.postCount() << '\n';
        std::cout << "COMMENTS: " << store.commentCount() << '\n';

        std::cout << "ALL C++17 ORM TESTS PASSED\n";

    } catch (const std::exception& error) {
        std::cerr << "ORM FAILURE: "
                  << error.what() << '\n';

        return 1;
    }

    return 0;
}
