#include <algorithm>
#include <chrono>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

enum class Action {
    Read,
    Create,
    Update,
    Delete,
    ManageUsers
};

enum class Decision {
    Allowed,
    Denied
};

enum class ResourceStatus {
    Active,
    Inactive
};

struct Permission {
    std::string resource;
    Action action;

    bool operator<(const Permission& other) const {
        if (resource != other.resource) {
            return resource < other.resource;
        }
        return static_cast<int>(action) <
               static_cast<int>(other.action);
    }

    bool operator==(const Permission& other) const {
        return resource == other.resource &&
               action == other.action;
    }
};

struct Role {
    std::string name;
    std::set<Permission> permissions;
};

struct User {
    std::string id;
    std::string tenant;
    bool active = true;
    bool authenticated = true;
    std::set<std::string> roles;
    std::set<Permission> explicitDenials;
};

struct Resource {
    std::string id;
    std::string type;
    std::string owner;
    std::string tenant;
    ResourceStatus status = ResourceStatus::Active;
    unsigned long version = 1;
};

struct BranchPolicy {
    bool tenantIsolation = true;
    bool ownershipRequired = false;
    bool authenticationRequired = true;
};

struct AuditRecord {
    std::string userId;
    std::string resourceId;
    std::string permission;
    Decision decision;
    std::string reason;
};

std::string actionName(Action action) {
    switch (action) {
        case Action::Read: return "read";
        case Action::Create: return "create";
        case Action::Update: return "update";
        case Action::Delete: return "delete";
        case Action::ManageUsers: return "manage_users";
    }
    throw std::logic_error("Unknown action.");
}

std::string permissionName(const Permission& permission) {
    return permission.resource + ":" + actionName(permission.action);
}

class GovernanceEngine {
private:
    std::map<std::string, User> users;
    std::map<std::string, Role> roles;
    std::map<std::string, Resource> resources;
    std::vector<AuditRecord> audit;

    const User& getUser(const std::string& id) const {
        auto it = users.find(id);

        if (it == users.end()) {
            throw std::runtime_error("Unknown user.");
        }

        return it->second;
    }

    User& getUser(const std::string& id) {
        auto it = users.find(id);

        if (it == users.end()) {
            throw std::runtime_error("Unknown user.");
        }

        return it->second;
    }

    const Resource& getResource(const std::string& id) const {
        auto it = resources.find(id);

        if (it == resources.end()) {
            throw std::runtime_error("Resource not found.");
        }

        if (it->second.status != ResourceStatus::Active) {
            throw std::runtime_error("Resource inactive.");
        }

        return it->second;
    }

    bool hasPermission(
        const User& user,
        const Permission& permission
    ) const {
        for (const auto& roleName : user.roles) {
            auto role = roles.find(roleName);

            if (role != roles.end() &&
                role->second.permissions.count(permission)) {
                return true;
            }
        }

        return false;
    }

public:
    void addRole(Role role) {
        if (role.name.empty()) {
            throw std::invalid_argument("Empty role name.");
        }

        if (!roles.emplace(role.name, std::move(role)).second) {
            throw std::invalid_argument("Duplicate role.");
        }
    }

    void addUser(User user) {
        if (user.id.empty() || user.tenant.empty()) {
            throw std::invalid_argument("Invalid user.");
        }

        if (!users.emplace(user.id, std::move(user)).second) {
            throw std::invalid_argument("Duplicate user.");
        }
    }

    void assignRole(
        const std::string& userId,
        const std::string& roleName
    ) {
        if (!roles.count(roleName)) {
            throw std::invalid_argument("Unknown role.");
        }

        getUser(userId).roles.insert(roleName);
    }

    void revokeRole(
        const std::string& userId,
        const std::string& roleName
    ) {
        getUser(userId).roles.erase(roleName);
    }

    void denyPermission(
        const std::string& userId,
        const Permission& permission
    ) {
        getUser(userId).explicitDenials.insert(permission);
    }

    void addResource(Resource resource) {
        if (resource.id.empty() ||
            resource.type.empty() ||
            resource.owner.empty()) {
            throw std::invalid_argument("Invalid resource.");
        }

        const User& owner = getUser(resource.owner);

        if (owner.tenant != resource.tenant) {
            throw std::invalid_argument("Owner tenant mismatch.");
        }

        if (!resources.emplace(resource.id, resource).second) {
            throw std::invalid_argument("Duplicate resource.");
        }
    }

    Decision authorize(
        const std::string& userId,
        const Permission& permission,
        const std::optional<std::string>& resourceId,
        const BranchPolicy& policy
    ) {
        Decision decision = Decision::Denied;
        std::string reason = "Access rejected.";

        try {
            const User& user = getUser(userId);

            if (policy.authenticationRequired &&
                !user.authenticated) {
                throw std::runtime_error("Authentication required.");
            }

            if (!user.active) {
                throw std::runtime_error("Account disabled.");
            }

            if (user.explicitDenials.count(permission)) {
                throw std::runtime_error("Explicit permission denial.");
            }

            const Resource* resource = nullptr;

            if (resourceId.has_value()) {
                resource = &getResource(*resourceId);

                if (policy.tenantIsolation &&
                    resource->tenant != user.tenant) {
                    throw std::runtime_error("Cross-tenant access denied.");
                }
            }

            if (!hasPermission(user, permission)) {
                throw std::runtime_error("Role permission missing.");
            }

            if (policy.ownershipRequired) {
                if (!resource) {
                    throw std::runtime_error(
                        "Ownership requires a resource."
                    );
                }

                if (resource->owner != user.id) {
                    throw std::runtime_error(
                        "Resource ownership required."
                    );
                }
            }

            decision = Decision::Allowed;
            reason = "Access granted.";

        } catch (const std::exception& error) {
            reason = error.what();
        }

        audit.push_back({
            userId,
            resourceId.value_or("NONE"),
            permissionName(permission),
            decision,
            reason
        });

        return decision;
    }

    bool updateResource(
        const std::string& userId,
        const std::string& resourceId,
        const std::string& newType
    ) {
        if (newType.empty()) {
            throw std::invalid_argument("Invalid resource type.");
        }

        BranchPolicy policy;
        policy.ownershipRequired = true;

        Decision result = authorize(
            userId,
            {"document", Action::Update},
            resourceId,
            policy
        );

        if (result == Decision::Denied) {
            return false;
        }

        auto& resource = resources.at(resourceId);
        resource.type = newType;
        ++resource.version;

        return true;
    }

    void printAudit() const {
        std::cout << "\nAuthorization audit\n";

        for (const auto& entry : audit) {
            std::cout
                << "User: " << entry.userId
                << " | Resource: " << entry.resourceId
                << " | Permission: " << entry.permission
                << " | Decision: "
                << (entry.decision == Decision::Allowed
                    ? "ALLOW" : "DENY")
                << " | Reason: " << entry.reason
                << '\n';
        }
    }

    void printStatistics() const {
        const auto denied = std::count_if(
            audit.begin(),
            audit.end(),
            [](const AuditRecord& record) {
                return record.decision == Decision::Denied;
            }
        );

        std::cout
            << "\nTotal decisions: " << audit.size()
            << "\nGranted: " << audit.size() - denied
            << "\nDenied: " << denied
            << '\n';
    }
};

int main() {
    try {
        GovernanceEngine engine;

        Permission read{"document", Action::Read};
        Permission update{"document", Action::Update};
        Permission manage{"user", Action::ManageUsers};

        engine.addRole({
            "reader",
            {read}
        });

        engine.addRole({
            "editor",
            {read, update}
        });

        engine.addRole({
            "administrator",
            {read, update, manage}
        });

        engine.addUser({
            "U201", "TENANT_A", true, true, {}, {}
        });

        engine.addUser({
            "U202", "TENANT_A", true, true, {}, {}
        });

        engine.addUser({
            "U203", "TENANT_B", true, true, {}, {}
        });

        engine.addUser({
            "U204", "TENANT_A", false, true, {}, {}
        });

        engine.assignRole("U201", "editor");
        engine.assignRole("U202", "reader");
        engine.assignRole("U203", "administrator");

        engine.addResource({
            "DOC201",
            "document",
            "U201",
            "TENANT_A",
            ResourceStatus::Active,
            1
        });

        BranchPolicy generalPolicy;
        BranchPolicy ownerPolicy;
        ownerPolicy.ownershipRequired = true;

        struct TestCase {
            std::string description;
            std::string user;
            Permission permission;
            std::optional<std::string> resource;
            BranchPolicy policy;
        };

        std::vector<TestCase> tests = {
            {
                "Editor reads own document",
                "U201", read, "DOC201", generalPolicy
            },
            {
                "Reader attempts update",
                "U202", update, "DOC201", generalPolicy
            },
            {
                "Administrator crosses tenant",
                "U203", read, "DOC201", generalPolicy
            },
            {
                "Disabled account",
                "U204", read, "DOC201", generalPolicy
            },
            {
                "Editor updates owned document",
                "U201", update, "DOC201", ownerPolicy
            },
            {
                "Reader attempts ownership access",
                "U202", read, "DOC201", ownerPolicy
            },
            {
                "Missing resource",
                "U201", read, "UNKNOWN", generalPolicy
            }
        };

        for (const auto& test : tests) {
            Decision decision = engine.authorize(
                test.user,
                test.permission,
                test.resource,
                test.policy
            );

            std::cout
                << test.description << ": "
                << (decision == Decision::Allowed
                    ? "ALLOWED" : "DENIED")
                << '\n';
        }

        std::cout << "\nResource update: "
                  << (engine.updateResource(
                        "U201",
                        "DOC201",
                        "revised-document"
                    ) ? "SUCCESS" : "REJECTED")
                  << '\n';

        engine.denyPermission("U201", read);

        std::cout << "Explicit denial: "
                  << (engine.authorize(
                        "U201",
                        read,
                        std::nullopt,
                        generalPolicy
                    ) == Decision::Allowed
                        ? "ALLOWED" : "DENIED")
                  << '\n';

        engine.printAudit();
        engine.printStatistics();

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
