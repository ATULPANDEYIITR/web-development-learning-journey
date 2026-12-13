#!/usr/bin/env python3
"""
Background Job Processing System

Features:
- Thread-safe job queue
- Concurrent worker threads
- Asynchronous job execution
- Exponential retry with configurable limits
- Scheduled and delayed jobs
- Job priorities
- Job status tracking
- Graceful shutdown
- Input validation
- Dead-letter queue
- Persistent execution history within the process
"""

from __future__ import annotations

import argparse
import heapq
import json
import logging
import threading
import time
import uuid

from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from enum import Enum
from typing import Any, Callable


logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(threadName)s %(message)s"
)

logger = logging.getLogger("background_jobs")


class JobStatus(str, Enum):
    PENDING = "pending"
    RUNNING = "running"
    RETRYING = "retrying"
    COMPLETED = "completed"
    FAILED = "failed"
    CANCELLED = "cancelled"


@dataclass
class Job:
    job_id: str
    name: str
    payload: dict[str, Any]
    priority: int
    max_retries: int
    scheduled_at: float
    status: JobStatus = JobStatus.PENDING
    attempts: int = 0
    created_at: float = field(default_factory=time.time)
    started_at: float | None = None
    completed_at: float | None = None
    last_error: str | None = None
    result: Any = None


class BackgroundJobQueue:

    def __init__(
        self,
        workers: int = 4,
        max_retries: int = 3,
        retry_delay: float = 1.0,
        max_jobs: int = 10000,
    ):
        if workers < 1:
            raise ValueError("Workers must be positive.")

        if max_retries < 0 or retry_delay < 0:
            raise ValueError("Invalid retry configuration.")

        if max_jobs < 1:
            raise ValueError("Maximum jobs must be positive.")

        self.max_retries = max_retries
        self.retry_delay = retry_delay
        self.max_jobs = max_jobs

        self.condition = threading.Condition()
        self.jobs: dict[str, Job] = {}
        self.queue: list[tuple[float, int, int, str]] = []
        self.dead_letters: list[str] = []

        self.handlers: dict[str, Callable[[dict], Any]] = {}

        self.sequence = 0
        self.stopping = False
        self.workers: list[threading.Thread] = []

    def register_handler(
        self,
        name: str,
        handler: Callable[[dict], Any]
    ) -> None:
        if not name or not callable(handler):
            raise ValueError("Invalid job handler.")

        with self.condition:
            if name in self.handlers:
                raise ValueError("Handler already registered.")

            self.handlers[name] = handler

    def submit(
        self,
        name: str,
        payload: dict[str, Any],
        priority: int = 5,
        delay: float = 0,
        max_retries: int | None = None,
    ) -> str:

        if not isinstance(payload, dict):
            raise ValueError("Payload must be a dictionary.")

        if not isinstance(priority, int) or isinstance(priority, bool):
            raise ValueError("Priority must be an integer.")

        if not 1 <= priority <= 10:
            raise ValueError("Priority must be between 1 and 10.")

        if delay < 0:
            raise ValueError("Delay cannot be negative.")

        retries = (
            self.max_retries if max_retries is None else max_retries
        )

        if not isinstance(retries, int) or retries < 0:
            raise ValueError("Invalid retry count.")

        with self.condition:
            if self.stopping:
                raise RuntimeError("Queue is shutting down.")

            if name not in self.handlers:
                raise ValueError("Unknown job handler.")

            if len(self.jobs) >= self.max_jobs:
                raise RuntimeError("Job capacity reached.")

            job_id = str(uuid.uuid4())

            job = Job(
                job_id=job_id,
                name=name,
                payload=payload.copy(),
                priority=priority,
                max_retries=retries,
                scheduled_at=time.time() + delay,
            )

            self.jobs[job_id] = job
            self._enqueue(job)

            self.condition.notify_all()

            return job_id

    def _enqueue(self, job: Job) -> None:
        self.sequence += 1

        heapq.heappush(
            self.queue,
            (
                job.scheduled_at,
                -job.priority,
                self.sequence,
                job.job_id,
            )
        )

    def start(self) -> None:
        with self.condition:
            if self.workers:
                raise RuntimeError("Workers already started.")

            if self.stopping:
                raise RuntimeError("Queue has stopped.")

            for index in range(4):
                worker = threading.Thread(
                    target=self._worker,
                    name=f"worker-{index + 1}",
                    daemon=False,
                )

                self.workers.append(worker)
                worker.start()

    def _worker(self) -> None:
        while True:
            with self.condition:

                while True:
                    if self.stopping and not self.queue:
                        return

                    if not self.queue:
                        self.condition.wait()
                        continue

                    scheduled_at, priority, sequence, job_id = self.queue[0]

                    remaining = scheduled_at - time.time()

                    if remaining > 0:
                        self.condition.wait(timeout=remaining)
                        continue

                    heapq.heappop(self.queue)

                    job = self.jobs.get(job_id)

                    if job is None or job.status not in (
                        JobStatus.PENDING,
                        JobStatus.RETRYING,
                    ):
                        continue

                    job.status = JobStatus.RUNNING
                    job.attempts += 1
                    job.started_at = time.time()

                    break

            self._execute(job)

    def _execute(self, job: Job) -> None:
        try:
            handler = self.handlers[job.name]

            result = handler(job.payload)

            with self.condition:
                job.result = result
                job.status = JobStatus.COMPLETED
                job.completed_at = time.time()

                logger.info("Job %s completed.", job.job_id)

                self.condition.notify_all()

        except Exception as exc:
            with self.condition:

                job.last_error = str(exc)

                if job.attempts <= job.max_retries:
                    job.status = JobStatus.RETRYING

                    delay = self.retry_delay * (
                        2 ** (job.attempts - 1)
                    )

                    job.scheduled_at = time.time() + delay

                    self._enqueue(job)

                    logger.warning(
                        "Job %s retry %s scheduled.",
                        job.job_id,
                        job.attempts,
                    )

                else:
                    job.status = JobStatus.FAILED
                    job.completed_at = time.time()

                    self.dead_letters.append(job.job_id)

                    logger.error(
                        "Job %s permanently failed: %s",
                        job.job_id,
                        exc,
                    )

                self.condition.notify_all()

    def get_job(self, job_id: str) -> dict[str, Any] | None:
        with self.condition:
            job = self.jobs.get(job_id)

            if job is None:
                return None

            return {
                "job_id": job.job_id,
                "name": job.name,
                "status": job.status.value,
                "attempts": job.attempts,
                "priority": job.priority,
                "scheduled_at": job.scheduled_at,
                "created_at": job.created_at,
                "completed_at": job.completed_at,
                "last_error": job.last_error,
                "result": job.result,
            }

    def cancel(self, job_id: str) -> bool:
        with self.condition:
            job = self.jobs.get(job_id)

            if job is None or job.status not in (
                JobStatus.PENDING,
                JobStatus.RETRYING,
            ):
                return False

            job.status = JobStatus.CANCELLED
            job.completed_at = time.time()

            self.condition.notify_all()

            return True

    def wait(self, job_id: str, timeout: float | None = None) -> bool:
        if timeout is not None and timeout < 0:
            raise ValueError("Timeout cannot be negative.")

        deadline = None if timeout is None else time.monotonic() + timeout

        terminal = {
            JobStatus.COMPLETED,
            JobStatus.FAILED,
            JobStatus.CANCELLED,
        }

        with self.condition:
            if job_id not in self.jobs:
                raise KeyError("Unknown job.")

            while self.jobs[job_id].status not in terminal:
                remaining = (
                    None if deadline is None
                    else deadline - time.monotonic()
                )

                if remaining is not None and remaining <= 0:
                    return False

                self.condition.wait(remaining)

            return True

    def shutdown(self, wait: bool = True) -> None:
        with self.condition:
            self.stopping = True

            self.condition.notify_all()

        if wait:
            for worker in self.workers:
                worker.join()


def send_email(payload: dict) -> dict:
    recipient = payload.get("recipient")

    if not isinstance(recipient, str) or "@" not in recipient:
        raise ValueError("Invalid recipient.")

    logger.info("Simulating email delivery to %s", recipient)

    return {"delivered": True, "recipient": recipient}


def generate_report(payload: dict) -> dict:
    report_type = payload.get("report_type")

    if not isinstance(report_type, str) or not report_type:
        raise ValueError("Invalid report type.")

    logger.info("Generating report: %s", report_type)

    return {"generated": True, "report_type": report_type}


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Background Job Processing System"
    )

    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--retry-delay", type=float, default=1.0)

    args = parser.parse_args()

    if args.workers < 1 or args.retry_delay < 0:
        parser.error("Invalid worker or retry configuration.")

    queue = BackgroundJobQueue(
        workers=args.workers,
        retry_delay=args.retry_delay,
    )

    queue.register_handler("email", send_email)
    queue.register_handler("report", generate_report)

    # Start the configured number of worker threads.
    queue.workers = []

    def start_workers():
        with queue.condition:
            for index in range(args.workers):
                worker = threading.Thread(
                    target=queue._worker,
                    name=f"worker-{index + 1}",
                )
                queue.workers.append(worker)
                worker.start()

    start_workers()

    try:
        email_id = queue.submit(
            "email",
            {"recipient": "user@example.com"},
            priority=8,
        )

        report_id = queue.submit(
            "report",
            {"report_type": "daily"},
            priority=5,
            delay=2,
        )

        for job_id in (email_id, report_id):
            queue.wait(job_id, timeout=60)
            print(json.dumps(queue.get_job(job_id), indent=2))

    except KeyboardInterrupt:
        logger.info("Shutdown requested.")

    finally:
        queue.shutdown(wait=True)


if __name__ == "__main__":
    main()
