"""Dependency-free HTTP probe, usable where no shell or curl exists (distroless image).

Usage: python -m quotes_api.healthcheck [URL ...]
Defaults to the local liveness endpoint. Exits non-zero if any URL does not return 2xx.
"""

from __future__ import annotations

import os
import sys
import urllib.error
import urllib.request


def check(url: str, timeout: float = 3.0) -> bool:
    if not url.startswith(("http://", "https://")):
        print(f"FAIL {url}: only http(s) URLs are allowed", file=sys.stderr)
        return False
    try:
        with urllib.request.urlopen(url, timeout=timeout) as response:  # noqa: S310
            ok = 200 <= response.status < 300
            print(f"{'OK  ' if ok else 'FAIL'} {response.status} {url}")
            return ok
    except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
        print(f"FAIL {url}: {exc}", file=sys.stderr)
        return False


def main(argv: list[str]) -> int:
    port = os.getenv("PORT", "8000")
    urls = argv or [f"http://127.0.0.1:{port}/healthz"]
    results = [check(url) for url in urls]
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
