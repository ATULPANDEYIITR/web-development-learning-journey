#include <algorithm>
#include <chrono>
#include <cmath>
#include <cctype>
#include <iomanip>
#include <iostream>
#include <list>
#include <map>
#include <mutex>
#include <optional>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

class CacheEngine {
private:
    using Clock = std::chrono::steady_clock;

    struct Entry {
        std::string value;
        Clock::time_point expiresAt;
        std::set<std::string> tags;
        bool noCache;
        std::string etag;
        std::list<std::string>::iterator position;
    };

    std::size_t capacity;
    std::list<std::string> lru;

    std::unordered_map<std::string, Entry> entries;

    mutable std::mutex mutex;

    struct Statistics {
        std::size_t hits = 0;
        std::size_t misses = 0;
        std::size_t writes = 0;
        std::size_t evictions = 0;
        std::size_t invalidations = 0;
        std::size_t expirations = 0;
    } stats;

    static void validateKey(const std::string& key) {
        if (key.empty() || key.find_first_not_of(" \t\n\r") ==
                               std::string::npos ||
            key.size() > 2048) {
            throw std::invalid_argument("Invalid cache key");
        }
    }

    static std::string trim(const std::string& value) {
        const auto start = value.find_first_not_of(" \t\r\n");

        if (start == std::string::npos) {
            return "";
        }

        const auto end = value.find_last_not_of(" \t\r\n");

        return value.substr(start, end - start + 1);
    }

    static std::string lowercase(std::string value) {
        std::transform(
            value.begin(), value.end(), value.begin(),
            [](unsigned char c) {
                return static_cast<char>(std::tolower(c));
            }
        );

        return value;
    }

    static std::map<std::string, std::string>
    parseCacheControl(const std::string& header) {
        std::map<std::string, std::string> directives;

        std::stringstream stream(header);
        std::string part;

        while (std::getline(stream, part, ',')) {
            part = trim(part);

            if (part.empty()) {
                continue;
            }

            const auto pos = part.find('=');

            if (pos == std::string::npos) {
                directives[lowercase(part)] = "true";
            } else {
                std::string name = lowercase(trim(part.substr(0, pos)));
                std::string value = trim(part.substr(pos + 1));

                if (value.size() >= 2 &&
                    value.front() == '"' &&
                    value.back() == '"') {
                    value = value.substr(1, value.size() - 2);
                }

                directives[name] = value;
            }
        }

        return directives;
    }

    void removeEntry(
        std::unordered_map<std::string, Entry>::iterator it
    ) {
        lru.erase(it->second.position);
        entries.erase(it);
    }

    std::size_t cleanupUnlocked() {
        const auto now = Clock::now();
        std::size_t removed = 0;

        for (auto it = entries.begin(); it != entries.end();) {
            if (now >= it->second.expiresAt) {
                lru.erase(it->second.position);
                it = entries.erase(it);
                removed++;
            } else {
                ++it;
            }
        }

        stats.expirations += removed;

        return removed;
    }

public:
    explicit CacheEngine(std::size_t maxEntries)
        : capacity(maxEntries) {
        if (capacity == 0) {
            throw std::invalid_argument(
                "Capacity must be positive"
            );
        }
    }

    bool put(
        const std::string& key,
        const std::string& value,
        double ttlSeconds = 60,
        const std::set<std::string>& tags = {},
        const std::string& cacheControl = "",
        const std::string& etag = ""
    ) {
        validateKey(key);

        if (!std::isfinite(ttlSeconds) || ttlSeconds < 0) {
            throw std::invalid_argument("Invalid TTL");
        }

        if (value.size() > 10'000'000 || etag.size() > 512) {
            throw std::invalid_argument("Value exceeds size limit");
        }

        for (const auto& tag : tags) {
            if (tag.empty() || tag.size() > 256 ||
                trim(tag).empty()) {
                throw std::invalid_argument("Invalid cache tag");
            }
        }

        const auto directives = parseCacheControl(cacheControl);

        if (directives.count("max-age")) {
            try {
                std::size_t parsed = 0;

                ttlSeconds = std::stod(
                    directives.at("max-age"), &parsed
                );

                if (parsed != directives.at("max-age").size() ||
                    !std::isfinite(ttlSeconds) ||
                    ttlSeconds < 0) {
                    throw std::invalid_argument("Invalid max-age");
                }
            } catch (...) {
                throw std::invalid_argument("Invalid max-age");
            }
        }

        std::lock_guard<std::mutex> guard(mutex);

        auto existing = entries.find(key);

        if (directives.count("no-store")) {
            if (existing != entries.end()) {
                removeEntry(existing);
            }

            return false;
        }

        if (existing != entries.end()) {
            removeEntry(existing);
        }

        const auto now = Clock::now();

        const auto remaining = std::chrono::duration<double>(
            Clock::time_point::max() - now
        ).count();

        if (ttlSeconds > remaining) {
            throw std::invalid_argument("TTL is too large");
        }

        const auto expiry = now +
            std::chrono::duration_cast<Clock::duration>(
                std::chrono::duration<double>(ttlSeconds)
            );

        lru.push_back(key);

        Entry entry{
            value,
            expiry,
            tags,
            directives.count("no-cache") > 0,
            etag,
            std::prev(lru.end())
        };

        entries.emplace(key, std::move(entry));

        stats.writes++;

        cleanupUnlocked();

        while (entries.size() > capacity) {
            const std::string oldest = lru.front();

            auto it = entries.find(oldest);

            if (it != entries.end()) {
                removeEntry(it);
            }

            stats.evictions++;
        }

        return true;
    }

    std::optional<std::string> get(const std::string& key) {
        validateKey(key);

        std::lock_guard<std::mutex> guard(mutex);

        auto it = entries.find(key);

        if (it == entries.end()) {
            stats.misses++;
            return std::nullopt;
        }

        if (Clock::now() >= it->second.expiresAt) {
            removeEntry(it);
            stats.expirations++;
            stats.misses++;
            return std::nullopt;
        }

        if (it->second.noCache) {
            stats.misses++;
            return std::nullopt;
        }

        lru.erase(it->second.position);
        lru.push_back(key);
        it->second.position = std::prev(lru.end());

        stats.hits++;

        return it->second.value;
    }

    bool invalidate(const std::string& key) {
        validateKey(key);

        std::lock_guard<std::mutex> guard(mutex);

        auto it = entries.find(key);

        if (it == entries.end()) {
            return false;
        }

        removeEntry(it);
        stats.invalidations++;

        return true;
    }

    std::size_t invalidateTag(const std::string& tag) {
        if (tag.empty() || trim(tag).empty()) {
            throw std::invalid_argument("Invalid tag");
        }

        std::lock_guard<std::mutex> guard(mutex);

        std::size_t removed = 0;

        for (auto it = entries.begin(); it != entries.end();) {
            if (it->second.tags.count(tag)) {
                lru.erase(it->second.position);
                it = entries.erase(it);
                removed++;
            } else {
                ++it;
            }
        }

        stats.invalidations += removed;

        return removed;
    }

    std::size_t invalidateAll() {
        std::lock_guard<std::mutex> guard(mutex);

        const std::size_t removed = entries.size();

        entries.clear();
        lru.clear();

        stats.invalidations += removed;

        return removed;
    }

    std::size_t cleanup() {
        std::lock_guard<std::mutex> guard(mutex);
        return cleanupUnlocked();
    }

    void printStats() {
        std::lock_guard<std::mutex> guard(mutex);

        cleanupUnlocked();

        const std::size_t total = stats.hits + stats.misses;

        const double hitRate = total
            ? static_cast<double>(stats.hits) / total
            : 0.0;

        std::cout << "\nCACHE STATISTICS\n"
                  << "Hits: " << stats.hits << '\n'
                  << "Misses: " << stats.misses << '\n'
                  << "Writes: " << stats.writes << '\n'
                  << "Evictions: " << stats.evictions << '\n'
                  << "Invalidations: " << stats.invalidations << '\n'
                  << "Expirations: " << stats.expirations << '\n'
                  << "Entries: " << entries.size() << '\n'
                  << "Capacity: " << capacity << '\n'
                  << "Hit rate: " << std::fixed
                  << std::setprecision(4) << hitRate << '\n';
    }
};

int main(int argc, char* argv[]) {
    try {
        std::size_t capacity = 1000;

        if (argc > 2) {
            throw std::invalid_argument(
                "Usage: cache [capacity]"
            );
        }

        if (argc == 2) {
            std::string input = argv[1];
            std::size_t parsed = 0;

            capacity = std::stoull(input, &parsed);

            if (parsed != input.size() || capacity == 0) {
                throw std::invalid_argument(
                    "Capacity must be a positive integer"
                );
            }
        }

        CacheEngine cache(capacity);

        std::cout << "APPLICATION CACHE\n";

        cache.put(
            "user:101",
            R"({"id":101,"name":"Alice"})",
            120,
            {"users", "profile"}
        );

        auto user = cache.get("user:101");

        std::cout << "User: "
                  << user.value_or("CACHE MISS") << '\n';

        std::cout << "\nHTTP CACHE\n";

        cache.put(
            "api:products",
            R"([{"id":1,"name":"Laptop"}])",
            300,
            {"products"},
            "public, max-age=300",
            "\"products-v1\""
        );

        std::cout << "Products: "
                  << cache.get("api:products").value_or("CACHE MISS")
                  << '\n';

        std::cout << "\nBROWSER CACHE\n";

        cache.put(
            "browser:/assets/app.js",
            "console.log('Application loaded');",
            3600,
            {"static-assets"},
            "public, max-age=3600"
        );

        std::cout << "Asset: "
                  << cache.get("browser:/assets/app.js").value_or("MISS")
                  << '\n';

        std::cout << "\nCACHE INVALIDATION\n";

        std::cout << "Removed: "
                  << cache.invalidateTag("products") << '\n';

        std::cout << "Products after invalidation: "
                  << cache.get("api:products").value_or("CACHE MISS")
                  << '\n';

        std::cout << "\nNO-STORE POLICY\n";

        std::cout << "Stored: "
                  << cache.put(
                      "private:session",
                      "sensitive-data",
                      60,
                      {},
                      "private, no-store"
                  ) << '\n';

        std::cout << "\nNO-CACHE POLICY\n";

        cache.put(
            "api:live",
            R"({"status":"active"})",
            60,
            {},
            "no-cache"
        );

        std::cout << "Live response: "
                  << cache.get("api:live").value_or("CACHE MISS")
                  << '\n';

        cache.printStats();

        return 0;

    } catch (const std::exception& error) {
        std::cerr << "Error: " << error.what() << '\n';
        return 1;
    }
}
