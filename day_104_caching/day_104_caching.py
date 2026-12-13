#!/usr/bin/env python3
"""
Multi-layer caching engine.
Features:
- Application-level caching
- HTTP Cache-Control directives
- Browser-cache simulation
- TTL expiration
- LRU eviction
- Tag-based invalidation
- Cache statistics
- Thread-safe operations
"""

from __future__ import annotations

import argparse
import json
import re
import threading
import time
from collections import OrderedDict
from dataclasses import dataclass, field
from typing import Optional


@dataclass
class CacheEntry:
    value: str
    expires_at: float
    tags: set[str] = field(default_factory=set)
    no_cache: bool = False
    etag: str = ""


class CacheEngine:
    def __init__(self, max_entries: int = 1000):
        if max_entries < 1:
            raise ValueError("max_entries must be positive")

        self.max_entries = max_entries
        self._entries: OrderedDict[str, CacheEntry] = OrderedDict()
        self._lock = threading.RLock()
        self._stats = {
            "hits": 0,
            "misses": 0,
            "writes": 0,
            "evictions": 0,
            "invalidations": 0,
            "expirations": 0,
        }

    @staticmethod
    def _validate_key(key: str) -> None:
        if not isinstance(key, str) or not key.strip():
            raise ValueError("Cache key must be a non-empty string")
        if len(key) > 2048:
            raise ValueError("Cache key exceeds 2048 characters")

    @staticmethod
    def _parse_cache_control(header: str) -> dict:
        if not isinstance(header, str):
            raise ValueError("Cache-Control must be a string")

        directives = {}

        for part in header.split(","):
            part = part.strip().lower()

            if not part:
                continue

            if "=" in part:
                name, value = part.split("=", 1)
                directives[name.strip()] = value.strip().strip('"')
            else:
                directives[part] = True

        return directives

    def put(
        self,
        key: str,
        value: str,
        ttl: float = 60,
        tags: Optional[set[str]] = None,
        cache_control: str = "",
        etag: str = "",
    ) -> bool:
        self._validate_key(key)

        if not isinstance(value, str):
            raise ValueError("Cache value must be a string")

        if not isinstance(ttl, (int, float)) or ttl < 0:
            raise ValueError("TTL must be a non-negative number")

        if ttl == float("inf") or ttl != ttl:
            raise ValueError("TTL must be finite")

        if len(value) > 10_000_000:
            raise ValueError("Cache value exceeds maximum size")

        directives = self._parse_cache_control(cache_control)

        if "max-age" in directives:
            try:
                ttl = float(directives["max-age"])
                if ttl < 0 or not (ttl < float("inf")):
                    raise ValueError("Invalid max-age")
            except (ValueError, TypeError):
                raise ValueError("Invalid Cache-Control max-age")

        if tags is None:
            tags = set()

        if not isinstance(tags, set):
            raise ValueError("Tags must be a set")

        if any(not isinstance(tag, str) or not tag.strip()
               or len(tag) > 256 for tag in tags):
            raise ValueError("Invalid cache tag")

        if not isinstance(etag, str) or len(etag) > 512:
            raise ValueError("Invalid ETag")

        with self._lock:
            if "no-store" in directives:
                self._entries.pop(key, None)
                return False

            self._entries[key] = CacheEntry(
                value=value,
                expires_at=time.monotonic() + ttl,
                tags=set(tags),
                no_cache="no-cache" in directives,
                etag=etag,
            )

            self._entries.move_to_end(key)
            self._stats["writes"] += 1

            self._evict_expired()

            while len(self._entries) > self.max_entries:
                self._entries.popitem(last=False)
                self._stats["evictions"] += 1

            return True

    def get(self, key: str) -> Optional[str]:
        self._validate_key(key)

        with self._lock:
            entry = self._entries.get(key)

            if entry is None:
                self._stats["misses"] += 1
                return None

            if time.monotonic() >= entry.expires_at:
                del self._entries[key]
                self._stats["expirations"] += 1
                self._stats["misses"] += 1
                return None

            if entry.no_cache:
                self._stats["misses"] += 1
                return None

            self._entries.move_to_end(key)
            self._stats["hits"] += 1

            return entry.value

    def invalidate(self, key: str) -> bool:
        self._validate_key(key)

        with self._lock:
            removed = self._entries.pop(key, None) is not None

            if removed:
                self._stats["invalidations"] += 1

            return removed

    def invalidate_tag(self, tag: str) -> int:
        if not isinstance(tag, str) or not tag.strip():
            raise ValueError("Tag must be non-empty")

        with self._lock:
            matching = [
                key for key, entry in self._entries.items()
                if tag in entry.tags
            ]

            for key in matching:
                del self._entries[key]

            self._stats["invalidations"] += len(matching)

            return len(matching)

    def invalidate_all(self) -> int:
        with self._lock:
            count = len(self._entries)
            self._entries.clear()
            self._stats["invalidations"] += count
            return count

    def _evict_expired(self) -> int:
        now = time.monotonic()
        expired = [
            key for key, entry in self._entries.items()
            if now >= entry.expires_at
        ]

        for key in expired:
            del self._entries[key]

        self._stats["expirations"] += len(expired)
        return len(expired)

    def cleanup(self) -> int:
        with self._lock:
            return self._evict_expired()

    def stats(self) -> dict:
        with self._lock:
            self._evict_expired()

            total = self._stats["hits"] + self._stats["misses"]

            return {
                **self._stats,
                "entries": len(self._entries),
                "capacity": self.max_entries,
                "hit_rate": (
                    round(self._stats["hits"] / total, 4)
                    if total else 0.0
                ),
            }

    def keys(self) -> list[str]:
        with self._lock:
            self._evict_expired()
            return list(self._entries.keys())


def demonstrate():
    cache = CacheEngine(max_entries=3)

    print("APPLICATION CACHE")

    cache.put(
        "user:101",
        '{"id":101,"name":"Alice"}',
        ttl=120,
        tags={"users", "profile"},
    )

    print("User:", cache.get("user:101"))

    print("\nHTTP CACHE")

    cache.put(
        "api:products",
        '[{"id":1,"name":"Laptop"}]',
        ttl=300,
        tags={"products"},
        cache_control="public, max-age=300",
        etag='"products-v1"',
    )

    print("Products:", cache.get("api:products"))

    print("\nBROWSER CACHE")

    cache.put(
        "browser:/assets/app.js",
        "console.log('Application loaded');",
        ttl=3600,
        cache_control="public, max-age=3600",
        tags={"static-assets"},
    )

    print("Asset:", cache.get("browser:/assets/app.js"))

    print("\nCACHE INVALIDATION")

    removed = cache.invalidate_tag("products")
    print("Invalidated product entries:", removed)
    print("Products after invalidation:", cache.get("api:products"))

    print("\nNO-STORE POLICY")

    stored = cache.put(
        "private:session",
        "sensitive-data",
        ttl=60,
        cache_control="private, no-store",
    )

    print("Stored:", stored)
    print("Session:", cache.get("private:session"))

    print("\nNO-CACHE POLICY")

    cache.put(
        "api:live",
        '{"status":"active"}',
        ttl=60,
        cache_control="no-cache",
    )

    print("Live response:", cache.get("api:live"))

    print("\nCACHE STATISTICS")
    print(json.dumps(cache.stats(), indent=2))


def main():
    parser = argparse.ArgumentParser(
        description="TTL, LRU and HTTP-aware caching engine"
    )

    parser.add_argument(
        "--capacity",
        type=int,
        default=1000,
        help="Maximum number of cache entries",
    )

    args = parser.parse_args()

    try:
        cache = CacheEngine(args.capacity)

        if args.capacity == 1000:
            demonstrate()
        else:
            cache.put("example", "Hello, Cache!", ttl=60)
            print(json.dumps({
                "value": cache.get("example"),
                "statistics": cache.stats(),
            }, indent=2))

    except (ValueError, TypeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
