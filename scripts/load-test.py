#!/usr/bin/env python3
"""Tiny dependency-free load generator used to make the HPA scale out.

Hits the CPU-bound /api/v1/work endpoint with N concurrent workers for a fixed duration.

    python3 scripts/load-test.py --url http://127.0.0.1:8090 --duration 90 --concurrency 16
"""

from __future__ import annotations

import argparse
import threading
import time
import urllib.error
import urllib.request
from collections import Counter


def worker(url: str, deadline: float, stats: Counter[str], lock: threading.Lock) -> None:
    while time.monotonic() < deadline:
        try:
            with urllib.request.urlopen(url, timeout=10) as response:  # noqa: S310
                key = str(response.status)
        except urllib.error.HTTPError as exc:
            key = str(exc.code)
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            key = "error"
        with lock:
            stats[key] += 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default="http://127.0.0.1:8090")
    parser.add_argument("--duration", type=int, default=90, help="seconds")
    parser.add_argument("--concurrency", type=int, default=16)
    parser.add_argument("--iterations", type=int, default=100_000)
    args = parser.parse_args()

    target = f"{args.url.rstrip('/')}/api/v1/work?iterations={args.iterations}"
    deadline = time.monotonic() + args.duration
    stats: Counter[str] = Counter()
    lock = threading.Lock()
    threads = [
        threading.Thread(target=worker, args=(target, deadline, stats, lock), daemon=True)
        for _ in range(args.concurrency)
    ]
    print(f"Load: {args.concurrency} workers x {args.duration}s -> {target}", flush=True)
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()

    total = sum(stats.values())
    summary = ", ".join(f"{code}={count}" for code, count in sorted(stats.items()))
    print(f"Done: {total} requests ({total / args.duration:.1f} req/s) [{summary}]", flush=True)
    return 0 if stats.get("200", 0) > 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
