"use strict";

/**
 * Background Job Processing System
 *
 * Features:
 * - Asynchronous job queue
 * - Concurrent workers
 * - Priority scheduling
 * - Delayed and scheduled execution
 * - Exponential retry
 * - Dead-letter queue
 * - Cancellation
 * - Job status tracking
 * - Graceful shutdown
 *
 * Runtime: Node.js 18+
 */

const { randomUUID } = require("node:crypto");
const { setTimeout: sleep } = require("node:timers/promises");

const JobStatus = Object.freeze({
    PENDING: "pending",
    RUNNING: "running",
    RETRYING: "retrying",
    COMPLETED: "completed",
    FAILED: "failed",
    CANCELLED: "cancelled"
});

class BackgroundJobQueue {
    constructor({
        workers = 4,
        maxRetries = 3,
        retryDelay = 1000,
        maxJobs = 10000
    } = {}) {
        if (!Number.isInteger(workers) || workers < 1) {
            throw new Error("Workers must be positive.");
        }

        if (!Number.isInteger(maxRetries) || maxRetries < 0) {
            throw new Error("Invalid retry count.");
        }

        if (!Number.isFinite(retryDelay) || retryDelay < 0) {
            throw new Error("Invalid retry delay.");
        }

        if (!Number.isInteger(maxJobs) || maxJobs < 1) {
            throw new Error("Invalid queue capacity.");
        }

        this.workerCount = workers;
        this.maxRetries = maxRetries;
        this.retryDelay = retryDelay;
        this.maxJobs = maxJobs;

        this.jobs = new Map();
        this.handlers = new Map();
        this.queue = [];
        this.deadLetters = [];

        this.stopping = false;
        this.started = false;
        this.activeWorkers = 0;

        this.waiters = new Map();
    }

    registerHandler(name, handler) {
        if (
            typeof name !== "string" ||
            !name.trim() ||
            typeof handler !== "function"
        ) {
            throw new Error("Invalid handler registration.");
        }

        if (this.handlers.has(name)) {
            throw new Error("Handler already registered.");
        }

        this.handlers.set(name, handler);
    }

    submit(name, payload, options = {}) {
        const {
            priority = 5,
            delay = 0,
            maxRetries = this.maxRetries
        } = options;

        if (!this.handlers.has(name)) {
            throw new Error("Unknown job handler.");
        }

        if (
            payload === null ||
            typeof payload !== "object" ||
            Array.isArray(payload)
        ) {
            throw new Error("Payload must be an object.");
        }

        if (!Number.isInteger(priority) || priority < 1 || priority > 10) {
            throw new Error("Priority must be between 1 and 10.");
        }

        if (!Number.isFinite(delay) || delay < 0) {
            throw new Error("Invalid delay.");
        }

        if (!Number.isInteger(maxRetries) || maxRetries < 0) {
            throw new Error("Invalid retry count.");
        }

        if (this.stopping) {
            throw new Error("Queue is shutting down.");
        }

        if (this.jobs.size >= this.maxJobs) {
            throw new Error("Queue capacity reached.");
        }

        const id = randomUUID();
        const now = Date.now();

        const job = {
            id,
            name,
            payload: structuredClone(payload),
            priority,
            maxRetries,
            attempts: 0,
            status: JobStatus.PENDING,
            scheduledAt: now + delay,
            createdAt: now,
            startedAt: null,
            completedAt: null,
            result: null,
            lastError: null
        };

        this.jobs.set(id, job);
        this.enqueue(job);

        return id;
    }

    enqueue(job) {
        this.queue.push(job);

        this.queue.sort((a, b) => {
            return (
                a.scheduledAt - b.scheduledAt ||
                b.priority - a.priority ||
                a.createdAt - b.createdAt
            );
        });
    }

    start() {
        if (this.started || this.stopping) {
            throw new Error("Queue cannot be started.");
        }

        this.started = true;

        this.workers = Array.from(
            { length: this.workerCount },
            (_, index) => this.worker(index + 1)
        );

        this.notifyWorkers();
    }

    async worker(workerId) {
        while (true) {
            if (
                this.stopping &&
                this.queue.length === 0 &&
                this.activeWorkers === 0
            ) {
                return;
            }

            const now = Date.now();

            const index = this.queue.findIndex(job => {
                return (
                    job.scheduledAt <= now &&
                    (
                        job.status === JobStatus.PENDING ||
                        job.status === JobStatus.RETRYING
                    )
                );
            });

            if (index === -1) {
                if (this.stopping && this.queue.length === 0) {
                    return;
                }

                const nextTime = this.queue.length
                    ? Math.max(1, this.queue[0].scheduledAt - Date.now())
                    : 1000;

                await sleep(Math.min(nextTime, 1000));
                continue;
            }

            const [job] = this.queue.splice(index, 1);

            if (
                job.status !== JobStatus.PENDING &&
                job.status !== JobStatus.RETRYING
            ) {
                continue;
            }

            job.status = JobStatus.RUNNING;
            job.attempts++;
            job.startedAt = Date.now();

            this.activeWorkers++;

            try {
                const result = await this.handlers.get(job.name)(
                    structuredClone(job.payload)
                );

                job.result = result;
                job.status = JobStatus.COMPLETED;
                job.completedAt = Date.now();

                console.log(`Worker ${workerId}: completed ${job.id}`);

            } catch (error) {
                job.lastError = String(error.message || error);

                if (job.attempts <= job.maxRetries) {
                    job.status = JobStatus.RETRYING;

                    job.scheduledAt =
                        Date.now() +
                        this.retryDelay * (2 ** (job.attempts - 1));

                    this.enqueue(job);

                } else {
                    job.status = JobStatus.FAILED;
                    job.completedAt = Date.now();

                    this.deadLetters.push(job.id);

                    console.error(
                        `Job ${job.id} permanently failed:`,
                        job.lastError
                    );
                }

            } finally {
                this.activeWorkers--;
                this.notifyJob(job.id);
            }
        }
    }

    notifyJob(id) {
        const waiters = this.waiters.get(id);

        if (waiters) {
            for (const resolve of waiters) {
                resolve();
            }

            this.waiters.delete(id);
        }
    }

    notifyWorkers() {
        // Workers periodically inspect the queue for newly submitted jobs.
    }

    getJob(id) {
        const job = this.jobs.get(id);

        return job ? structuredClone(job) : null;
    }

    cancel(id) {
        const job = this.jobs.get(id);

        if (
            !job ||
            ![
                JobStatus.PENDING,
                JobStatus.RETRYING
            ].includes(job.status)
        ) {
            return false;
        }

        job.status = JobStatus.CANCELLED;
        job.completedAt = Date.now();

        this.notifyJob(id);

        return true;
    }

    async wait(id, timeout = 30000) {
        const job = this.jobs.get(id);

        if (!job) {
            throw new Error("Unknown job.");
        }

        if (
            [
                JobStatus.COMPLETED,
                JobStatus.FAILED,
                JobStatus.CANCELLED
            ].includes(job.status)
        ) {
            return true;
        }

        if (!Number.isFinite(timeout) || timeout < 0) {
            throw new Error("Invalid timeout.");
        }

        return new Promise(resolve => {
            let finished = false;

            const complete = value => {
                if (finished) return;

                finished = true;
                clearTimeout(timer);

                const waiters = this.waiters.get(id);

                if (waiters) {
                    this.waiters.set(
                        id,
                        waiters.filter(callback => callback !== onComplete)
                    );
                }

                resolve(value);
            };

            const onComplete = () => complete(true);

            if (!this.waiters.has(id)) {
                this.waiters.set(id, []);
            }

            this.waiters.get(id).push(onComplete);

            const timer = setTimeout(
                () => complete(false),
                timeout
            );

            const current = this.jobs.get(id);

            if (
                [
                    JobStatus.COMPLETED,
                    JobStatus.FAILED,
                    JobStatus.CANCELLED
                ].includes(current.status)
            ) {
                complete(true);
            }
        });
    }

    async shutdown() {
        this.stopping = true;

        if (!this.started) {
            return;
        }

        await Promise.all(this.workers);
    }
}

async function sendEmail(payload) {
    if (
        typeof payload.recipient !== "string" ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(payload.recipient)
    ) {
        throw new Error("Invalid recipient.");
    }

    console.log("Simulating email:", payload.recipient);

    return {
        delivered: true,
        recipient: payload.recipient
    };
}

async function generateReport(payload) {
    if (
        typeof payload.reportType !== "string" ||
        !payload.reportType.trim()
    ) {
        throw new Error("Invalid report type.");
    }

    return {
        generated: true,
        reportType: payload.reportType
    };
}

async function main() {
    const queue = new BackgroundJobQueue({
        workers: 4,
        maxRetries: 3,
        retryDelay: 1000
    });

    queue.registerHandler("email", sendEmail);
    queue.registerHandler("report", generateReport);

    queue.start();

    try {
        const emailId = queue.submit(
            "email",
            { recipient: "user@example.com" },
            { priority: 8 }
        );

        const reportId = queue.submit(
            "report",
            { reportType: "daily" },
            { priority: 5, delay: 2000 }
        );

        for (const id of [emailId, reportId]) {
            const completed = await queue.wait(id, 30000);

            if (!completed) {
                console.log("Job timed out:", id);
            }

            console.log(JSON.stringify(queue.getJob(id), null, 2));
        }

    } finally {
        await queue.shutdown();
    }
}

if (require.main === module) {
    main().catch(error => {
        console.error(error);
        process.exitCode = 1;
    });
}

module.exports = {
    BackgroundJobQueue,
    JobStatus
};
