import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.PriorityBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Function;

/**
 * Background Job Processing System
 *
 * Java 17 implementation.
 *
 * Features:
 * - Concurrent workers
 * - Priority-based scheduling
 * - Delayed jobs
 * - Retry with exponential backoff
 * - Dead-letter queue
 * - Job cancellation
 * - Job status monitoring
 * - Graceful shutdown
 */

public class BackgroundJobSystem implements AutoCloseable {

    enum JobStatus {
        PENDING,
        RUNNING,
        RETRYING,
        COMPLETED,
        FAILED,
        CANCELLED
    }

    static final class Job {

        final String id;
        final String name;
        final Map<String, String> payload;
        final int priority;
        final int maxRetries;
        final Instant createdAt;

        volatile JobStatus status;
        volatile int attempts;
        volatile Instant scheduledAt;
        volatile Instant startedAt;
        volatile Instant completedAt;
        volatile String result;
        volatile String lastError;

        final CompletableFuture<Job> completion =
            new CompletableFuture<>();

        Job(
            String name,
            Map<String, String> payload,
            int priority,
            int maxRetries,
            Duration delay
        ) {
            this.id = UUID.randomUUID().toString();
            this.name = name;
            this.payload = Map.copyOf(payload);
            this.priority = priority;
            this.maxRetries = maxRetries;

            this.createdAt = Instant.now();
            this.scheduledAt = createdAt.plus(delay);

            this.status = JobStatus.PENDING;
        }
    }

    private record QueueItem(
        Job job,
        Instant scheduledAt,
        long sequence
    ) {}

    private final PriorityBlockingQueue<QueueItem> queue =
        new PriorityBlockingQueue<>(
            100,
            Comparator
                .comparing(QueueItem::scheduledAt)
                .thenComparing(
                    item -> -item.job().priority
                )
                .thenComparingLong(QueueItem::sequence)
        );

    private final Map<String, Job> jobs =
        new ConcurrentHashMap<>();

    private final Map<String, Function<Map<String, String>, String>>
        handlers = new ConcurrentHashMap<>();

    private final List<String> deadLetters =
        java.util.Collections.synchronizedList(
            new ArrayList<>()
        );

    private final AtomicLong sequence = new AtomicLong();

    private final AtomicBoolean stopping =
        new AtomicBoolean(false);

    private final List<Thread> workers = new ArrayList<>();

    private final int workerCount;
    private final int defaultMaxRetries;
    private final long retryDelayMillis;
    private final int maxJobs;

    public BackgroundJobSystem(
        int workerCount,
        int defaultMaxRetries,
        long retryDelayMillis,
        int maxJobs
    ) {
        if (
            workerCount < 1 ||
            defaultMaxRetries < 0 ||
            retryDelayMillis < 0 ||
            maxJobs < 1
        ) {
            throw new IllegalArgumentException(
                "Invalid queue configuration."
            );
        }

        this.workerCount = workerCount;
        this.defaultMaxRetries = defaultMaxRetries;
        this.retryDelayMillis = retryDelayMillis;
        this.maxJobs = maxJobs;
    }

    public void registerHandler(
        String name,
        Function<Map<String, String>, String> handler
    ) {
        if (
            name == null ||
            name.isBlank() ||
            handler == null
        ) {
            throw new IllegalArgumentException(
                "Invalid handler."
            );
        }

        if (stopping.get() || !workers.isEmpty()) {
            throw new IllegalStateException(
                "Register handlers before startup."
            );
        }

        if (handlers.putIfAbsent(name, handler) != null) {
            throw new IllegalArgumentException(
                "Handler already registered."
            );
        }
    }

    public synchronized void start() {
        if (!workers.isEmpty() || stopping.get()) {
            throw new IllegalStateException(
                "Invalid startup state."
            );
        }

        for (int i = 0; i < workerCount; i++) {
            Thread worker = new Thread(
                this::workerLoop,
                "background-worker-" + (i + 1)
            );

            workers.add(worker);
            worker.start();
        }
    }

    public String submit(
        String name,
        Map<String, String> payload,
        int priority,
        Duration delay,
        Integer maxRetries
    ) {
        if (name == null || !handlers.containsKey(name)) {
            throw new IllegalArgumentException(
                "Unknown job handler."
            );
        }

        if (payload == null || payload.containsKey(null)) {
            throw new IllegalArgumentException(
                "Invalid payload."
            );
        }

        if (priority < 1 || priority > 10) {
            throw new IllegalArgumentException(
                "Priority must be between 1 and 10."
            );
        }

        if (delay == null || delay.isNegative()) {
            throw new IllegalArgumentException(
                "Invalid scheduling delay."
            );
        }

        int retries = maxRetries == null
            ? defaultMaxRetries
            : maxRetries;

        if (retries < 0) {
            throw new IllegalArgumentException(
                "Invalid retry count."
            );
        }

        if (stopping.get()) {
            throw new IllegalStateException(
                "Queue is shutting down."
            );
        }

        if (jobs.size() >= maxJobs) {
            throw new IllegalStateException(
                "Queue capacity reached."
            );
        }

        Job job = new Job(
            name,
            payload,
            priority,
            retries,
            delay
        );

        Job previous = jobs.putIfAbsent(job.id, job);

        if (previous != null) {
            throw new IllegalStateException(
                "Job identifier collision."
            );
        }

        queue.offer(
            new QueueItem(
                job,
                job.scheduledAt,
                sequence.incrementAndGet()
            )
        );

        return job.id;
    }

    private void workerLoop() {
        while (true) {
            if (stopping.get() && queue.isEmpty()) {
                return;
            }

            try {
                QueueItem item = queue.poll(
                    250,
                    TimeUnit.MILLISECONDS
                );

                if (item == null) {
                    continue;
                }

                Job job = item.job();

                if (
                    job.status != JobStatus.PENDING &&
                    job.status != JobStatus.RETRYING
                ) {
                    continue;
                }

                long remaining = Duration.between(
                    Instant.now(),
                    item.scheduledAt()
                ).toMillis();

                if (remaining > 0) {
                    Thread.sleep(remaining);

                    queue.offer(
                        new QueueItem(
                            job,
                            item.scheduledAt(),
                            item.sequence()
                        )
                    );

                    continue;
                }

                job.status = JobStatus.RUNNING;
                job.attempts++;
                job.startedAt = Instant.now();

                execute(job);

            } catch (InterruptedException error) {
                if (stopping.get()) {
                    Thread.currentThread().interrupt();
                    return;
                }
            }
        }
    }

    private void execute(Job job) {
        try {
            Function<Map<String, String>, String> handler =
                handlers.get(job.name);

            if (handler == null) {
                throw new IllegalStateException(
                    "Handler unavailable."
                );
            }

            String result = handler.apply(job.payload);

            job.result = result;
            job.status = JobStatus.COMPLETED;
            job.completedAt = Instant.now();

            job.completion.complete(job);

        } catch (Exception error) {
            job.lastError = error.getMessage() == null
                ? error.getClass().getSimpleName()
                : error.getMessage();

            if (job.attempts <= job.maxRetries) {
                job.status = JobStatus.RETRYING;

                long multiplier = 1L <<
                    Math.min(job.attempts - 1, 20);

                long delay;

                try {
                    delay = Math.multiplyExact(
                        retryDelayMillis,
                        multiplier
                    );
                } catch (ArithmeticException exception) {
                    delay = Long.MAX_VALUE;
                }

                job.scheduledAt = Instant.now().plusMillis(delay);

                queue.offer(
                    new QueueItem(
                        job,
                        job.scheduledAt,
                        sequence.incrementAndGet()
                    )
                );

            } else {
                job.status = JobStatus.FAILED;
                job.completedAt = Instant.now();

                deadLetters.add(job.id);

                job.completion.complete(job);
            }
        }
    }

    public Job getJob(String id) {
        return jobs.get(id);
    }

    public boolean cancel(String id) {
        Job job = jobs.get(id);

        if (job == null) {
            return false;
        }

        synchronized (job) {
            if (
                job.status != JobStatus.PENDING &&
                job.status != JobStatus.RETRYING
            ) {
                return false;
            }

            job.status = JobStatus.CANCELLED;
            job.completedAt = Instant.now();

            job.completion.complete(job);

            return true;
        }
    }

    public boolean waitFor(String id, Duration timeout)
        throws Exception {

        Job job = jobs.get(id);

        if (job == null) {
            throw new IllegalArgumentException(
                "Unknown job."
            );
        }

        if (timeout == null || timeout.isNegative()) {
            throw new IllegalArgumentException(
                "Invalid timeout."
            );
        }

        try {
            job.completion.get(
                timeout.toMillis(),
                TimeUnit.MILLISECONDS
            );

            return true;

        } catch (java.util.concurrent.TimeoutException error) {
            return false;
        }
    }

    public List<String> getDeadLetters() {
        synchronized (deadLetters) {
            return List.copyOf(deadLetters);
        }
    }

    @Override
    public void close() {
        stopping.set(true);

        for (Thread worker : workers) {
            worker.interrupt();
        }

        for (Thread worker : workers) {
            try {
                worker.join();
            } catch (InterruptedException error) {
                Thread.currentThread().interrupt();
                break;
            }
        }
    }

    private static String sendEmail(
        Map<String, String> payload
    ) {
        String recipient = payload.get("recipient");

        if (
            recipient == null ||
            !recipient.matches("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$")
        ) {
            throw new IllegalArgumentException(
                "Invalid email recipient."
            );
        }

        System.out.println(
            "Simulating email delivery to " + recipient
        );

        return "Email delivery simulated.";
    }

    private static String generateReport(
        Map<String, String> payload
    ) {
        String type = payload.get("report_type");

        if (type == null || type.isBlank()) {
            throw new IllegalArgumentException(
                "Invalid report type."
            );
        }

        return "Report generated: " + type;
    }

    public static void main(String[] args) {
        try (
            BackgroundJobSystem system =
                new BackgroundJobSystem(4, 3, 1000, 10000)
        ) {
            system.registerHandler(
                "email",
                BackgroundJobSystem::sendEmail
            );

            system.registerHandler(
                "report",
                BackgroundJobSystem::generateReport
            );

            system.start();

            String emailId = system.submit(
                "email",
                Map.of("recipient", "user@example.com"),
                8,
                Duration.ZERO,
                null
            );

            String reportId = system.submit(
                "report",
                Map.of("report_type", "daily"),
                5,
                Duration.ofSeconds(2),
                null
            );

            system.waitFor(emailId, Duration.ofSeconds(30));
            system.waitFor(reportId, Duration.ofSeconds(30));

            for (String id : List.of(emailId, reportId)) {
                Job job = system.getJob(id);

                System.out.println(
                    "Job ID: " + job.id +
                    ", Status: " + job.status +
                    ", Attempts: " + job.attempts +
                    ", Result: " + job.result
                );
            }

        } catch (Exception error) {
            System.err.println(
                "Background job system failed: " +
                error.getMessage()
            );

            System.exitCode = 1;
        }
    }
}
