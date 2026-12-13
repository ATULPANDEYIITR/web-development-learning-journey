#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdint>
#include <exception>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <mutex>
#include <queue>
#include <stdexcept>
#include <string>
#include <thread>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * Background Job Processing System
 *
 * C++17 implementation.
 *
 * Features:
 * - Thread-safe priority queue
 * - Multiple worker threads
 * - Scheduled jobs
 * - Exponential retries
 * - Dead-letter queue
 * - Job cancellation
 * - Status tracking
 * - Graceful shutdown
 */

enum class JobStatus {
    Pending,
    Running,
    Retrying,
    Completed,
    Failed,
    Cancelled
};

std::string statusToString(JobStatus status) {
    switch (status) {
        case JobStatus::Pending: return "pending";
        case JobStatus::Running: return "running";
        case JobStatus::Retrying: return "retrying";
        case JobStatus::Completed: return "completed";
        case JobStatus::Failed: return "failed";
        case JobStatus::Cancelled: return "cancelled";
    }

    return "unknown";
}

using Payload = std::map<std::string, std::string>;
using Handler = std::function<std::string(const Payload&)>;

struct Job {
    std::string id;
    std::string name;
    Payload payload;

    int priority;
    int maxRetries;
    int attempts = 0;

    JobStatus status = JobStatus::Pending;

    std::chrono::steady_clock::time_point scheduledAt;
    std::string result;
    std::string lastError;
};

struct QueueItem {
    std::chrono::steady_clock::time_point scheduledAt;
    int priority;
    std::uint64_t sequence;
    std::string jobId;

    bool operator>(const QueueItem& other) const {
        if (scheduledAt != other.scheduledAt) {
            return scheduledAt > other.scheduledAt;
        }

        if (priority != other.priority) {
            return priority < other.priority;
        }

        return sequence > other.sequence;
    }
};

class BackgroundJobQueue {
private:
    mutable std::mutex mutex_;
    std::condition_variable condition_;

    std::unordered_map<std::string, Job> jobs_;
    std::unordered_map<std::string, Handler> handlers_;

    std::priority_queue<
        QueueItem,
        std::vector<QueueItem>,
        std::greater<QueueItem>
    > queue_;

    std::vector<std::thread> workers_;
    std::vector<std::string> deadLetters_;

    std::uint64_t sequence_ = 0;
    std::uint64_t idCounter_ = 0;

    bool stopping_ = false;
    bool started_ = false;

    int maxRetries_;
    int workerCount_;
    std::chrono::milliseconds retryDelay_;
    std::size_t maxJobs_;

    std::string generateId() {
        return "job-" + std::to_string(++idCounter_);
    }

    void enqueue(const Job& job) {
        queue_.push({
            job.scheduledAt,
            job.priority,
            ++sequence_,
            job.id
        });
    }

    void workerLoop() {
        while (true) {
            Job current;

            {
                std::unique_lock<std::mutex> lock(mutex_);

                while (true) {
                    if (stopping_ && queue_.empty()) {
                        return;
                    }

                    if (queue_.empty()) {
                        condition_.wait(lock);
                        continue;
                    }

                    const auto item = queue_.top();

                    const auto now =
                        std::chrono::steady_clock::now();

                    if (item.scheduledAt > now) {
                        condition_.wait_until(lock, item.scheduledAt);
                        continue;
                    }

                    queue_.pop();

                    auto it = jobs_.find(item.jobId);

                    if (it == jobs_.end()) {
                        continue;
                    }

                    Job& job = it->second;

                    if (
                        job.status != JobStatus::Pending &&
                        job.status != JobStatus::Retrying
                    ) {
                        continue;
                    }

                    job.status = JobStatus::Running;
                    ++job.attempts;

                    current = job;

                    break;
                }
            }

            execute(current);
        }
    }

    void execute(const Job& snapshot) {
        std::string result;

        try {
            Handler handler;

            {
                std::lock_guard<std::mutex> lock(mutex_);

                auto it = handlers_.find(snapshot.name);

                if (it == handlers_.end()) {
                    throw std::runtime_error("Handler not found.");
                }

                handler = it->second;
            }

            result = handler(snapshot.payload);

            std::lock_guard<std::mutex> lock(mutex_);

            auto& job = jobs_.at(snapshot.id);

            if (job.status == JobStatus::Running) {
                job.result = result;
                job.status = JobStatus::Completed;
            }

            condition_.notify_all();

        } catch (const std::exception& error) {
            std::lock_guard<std::mutex> lock(mutex_);

            auto& job = jobs_.at(snapshot.id);

            job.lastError = error.what();

            if (job.attempts <= job.maxRetries) {
                job.status = JobStatus::Retrying;

                const auto delay = retryDelay_ *
                    (1LL << std::min(job.attempts - 1, 20));

                job.scheduledAt =
                    std::chrono::steady_clock::now() + delay;

                enqueue(job);

            } else {
                job.status = JobStatus::Failed;
                deadLetters_.push_back(job.id);
            }

            condition_.notify_all();
        }
    }

public:
    BackgroundJobQueue(
        int workers = 4,
        int maxRetries = 3,
        std::chrono::milliseconds retryDelay =
            std::chrono::milliseconds(1000),
        std::size_t maxJobs = 10000
    )
        : workerCount_(workers),
          maxRetries_(maxRetries),
          retryDelay_(retryDelay),
          maxJobs_(maxJobs) {

        if (
            workers < 1 ||
            maxRetries < 0 ||
            retryDelay.count() < 0 ||
            maxJobs == 0
        ) {
            throw std::invalid_argument(
                "Invalid queue configuration."
            );
        }
    }

    BackgroundJobQueue(const BackgroundJobQueue&) = delete;
    BackgroundJobQueue& operator=(const BackgroundJobQueue&) = delete;

    void registerHandler(
        const std::string& name,
        Handler handler
    ) {
        if (name.empty() || !handler) {
            throw std::invalid_argument("Invalid handler.");
        }

        std::lock_guard<std::mutex> lock(mutex_);

        if (started_ || stopping_) {
            throw std::logic_error(
                "Handlers must be registered before startup."
            );
        }

        if (handlers_.count(name)) {
            throw std::invalid_argument("Handler already registered.");
        }

        handlers_.emplace(name, std::move(handler));
    }

    void start() {
        std::lock_guard<std::mutex> lock(mutex_);

        if (started_ || stopping_) {
            throw std::logic_error("Invalid startup state.");
        }

        started_ = true;

        for (int i = 0; i < workerCount_; ++i) {
            workers_.emplace_back(
                &BackgroundJobQueue::workerLoop,
                this
            );
        }
    }

    std::string submit(
        const std::string& name,
        Payload payload,
        int priority = 5,
        int maxRetries = -1,
        std::chrono::milliseconds delay =
            std::chrono::milliseconds(0)
    ) {
        if (priority < 1 || priority > 10 || delay.count() < 0) {
            throw std::invalid_argument("Invalid job options.");
        }

        std::lock_guard<std::mutex> lock(mutex_);

        if (!started_ || stopping_) {
            throw std::logic_error("Queue is not accepting jobs.");
        }

        if (!handlers_.count(name)) {
            throw std::invalid_argument("Unknown handler.");
        }

        if (jobs_.size() >= maxJobs_) {
            throw std::runtime_error("Queue capacity reached.");
        }

        const std::string id = generateId();

        Job job;

        job.id = id;
        job.name = name;
        job.payload = std::move(payload);
        job.priority = priority;
        job.maxRetries =
            maxRetries < 0 ? maxRetries_ : maxRetries;

        if (job.maxRetries < 0) {
            throw std::invalid_argument("Invalid retry count.");
        }

        job.scheduledAt =
            std::chrono::steady_clock::now() + delay;

        jobs_.emplace(id, job);

        enqueue(job);

        condition_.notify_all();

        return id;
    }

    bool cancel(const std::string& id) {
        std::lock_guard<std::mutex> lock(mutex_);

        auto it = jobs_.find(id);

        if (it == jobs_.end()) {
            return false;
        }

        Job& job = it->second;

        if (
            job.status != JobStatus::Pending &&
            job.status != JobStatus::Retrying
        ) {
            return false;
        }

        job.status = JobStatus::Cancelled;

        condition_.notify_all();

        return true;
    }

    bool waitFor(
        const std::string& id,
        std::chrono::milliseconds timeout
    ) {
        if (timeout.count() < 0) {
            throw std::invalid_argument("Invalid timeout.");
        }

        std::unique_lock<std::mutex> lock(mutex_);

        if (!jobs_.count(id)) {
            throw std::invalid_argument("Unknown job.");
        }

        return condition_.wait_for(
            lock,
            timeout,
            [&]() {
                const auto status = jobs_.at(id).status;

                return (
                    status == JobStatus::Completed ||
                    status == JobStatus::Failed ||
                    status == JobStatus::Cancelled
                );
            }
        );
    }

    void printJob(const std::string& id) const {
        std::lock_guard<std::mutex> lock(mutex_);

        auto it = jobs_.find(id);

        if (it == jobs_.end()) {
            throw std::invalid_argument("Unknown job.");
        }

        const Job& job = it->second;

        std::cout
            << "ID: " << job.id << '\n'
            << "Name: " << job.name << '\n'
            << "Status: " << statusToString(job.status) << '\n'
            << "Attempts: " << job.attempts << '\n'
            << "Result: " << job.result << '\n'
            << "Error: " << job.lastError << '\n';
    }

    void shutdown() {
        {
            std::lock_guard<std::mutex> lock(mutex_);

            if (stopping_) {
                return;
            }

            stopping_ = true;
        }

        condition_.notify_all();

        for (auto& worker : workers_) {
            if (worker.joinable()) {
                worker.join();
            }
        }
    }

    ~BackgroundJobQueue() {
        shutdown();
    }
};

std::string sendEmail(const Payload& payload) {
    auto it = payload.find("recipient");

    if (
        it == payload.end() ||
        it->second.find('@') == std::string::npos
    ) {
        throw std::invalid_argument("Invalid recipient.");
    }

    std::cout << "Sending email to " << it->second << '\n';

    return "Email delivery simulated.";
}

std::string generateReport(const Payload& payload) {
    auto it = payload.find("report_type");

    if (it == payload.end() || it->second.empty()) {
        throw std::invalid_argument("Invalid report type.");
    }

    return "Report generated: " + it->second;
}

int main() {
    try {
        BackgroundJobQueue queue(
            4,
            3,
            std::chrono::milliseconds(1000)
        );

        queue.registerHandler("email", sendEmail);
        queue.registerHandler("report", generateReport);

        queue.start();

        const auto emailId = queue.submit(
            "email",
            {{"recipient", "user@example.com"}},
            8
        );

        const auto reportId = queue.submit(
            "report",
            {{"report_type", "daily"}},
            5,
            -1,
            std::chrono::milliseconds(2000)
        );

        if (!queue.waitFor(emailId, std::chrono::seconds(30))) {
            std::cerr << "Email job timed out.\n";
        }

        if (!queue.waitFor(reportId, std::chrono::seconds(30))) {
            std::cerr << "Report job timed out.\n";
        }

        queue.printJob(emailId);
        queue.printJob(reportId);

        queue.shutdown();

    } catch (const std::exception& error) {
        std::cerr << "Fatal error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
