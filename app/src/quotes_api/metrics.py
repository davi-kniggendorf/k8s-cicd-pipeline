"""Prometheus instrumentation implemented as a lightweight ASGI middleware."""

from __future__ import annotations

import logging
import time
from typing import TYPE_CHECKING

from prometheus_client import (
    CollectorRegistry,
    Counter,
    Gauge,
    GCCollector,
    Histogram,
    PlatformCollector,
    ProcessCollector,
)
from starlette.routing import Match

if TYPE_CHECKING:
    from starlette.types import ASGIApp, Message, Receive, Scope, Send

    from quotes_api.config import Settings

logger = logging.getLogger("quotes_api.access")

# Probe and scrape traffic is high-frequency noise; keep it out of the access log.
_QUIET_PATHS = frozenset({"/healthz", "/readyz", "/metrics"})


def route_template(scope: Scope) -> str:
    """Return the route template (e.g. /api/v1/quotes/{quote_id}) to keep label cardinality
    bounded. Unknown paths are grouped under "unmatched"."""
    route = scope.get("route")
    if route is not None and getattr(route, "path", None):
        return route.path
    # Routes such as /docs are not API routes and do not set scope["route"]; resolve them.
    app = scope.get("app")
    for candidate in getattr(getattr(app, "router", None), "routes", ()):
        match, _ = candidate.matches(scope)
        if match in (Match.FULL, Match.PARTIAL):
            return getattr(candidate, "path", "unmatched")
    return "unmatched"


class Metrics:
    """Holds a dedicated registry so every app instance (and test) is isolated."""

    def __init__(self, settings: Settings) -> None:
        self.registry = CollectorRegistry(auto_describe=True)
        ProcessCollector(registry=self.registry)
        PlatformCollector(registry=self.registry)
        GCCollector(registry=self.registry)

        self.requests = Counter(
            "http_requests_total",
            "Total HTTP requests processed.",
            ["method", "route", "status"],
            registry=self.registry,
        )
        self.latency = Histogram(
            "http_request_duration_seconds",
            "HTTP request latency in seconds.",
            ["method", "route"],
            buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0),
            registry=self.registry,
        )
        self.in_progress = Gauge(
            "http_requests_in_progress",
            "HTTP requests currently being processed.",
            registry=self.registry,
        )
        self.quotes_served = Counter(
            "quotes_served_total",
            "Quotes returned by the business endpoints.",
            ["endpoint"],
            registry=self.registry,
        )
        build_info = Gauge(
            "app_build_info",
            "Build metadata of the running service (value is always 1).",
            ["version", "commit", "build_date", "environment"],
            registry=self.registry,
        )
        build_info.labels(
            version=settings.version,
            commit=settings.commit,
            build_date=settings.build_date,
            environment=settings.environment,
        ).set(1)


class PrometheusMiddleware:
    """Records request count, latency and concurrency, labelled by route template."""

    def __init__(self, app: ASGIApp, metrics: Metrics) -> None:
        self.app = app
        self.metrics = metrics

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        status_code = 500
        start = time.perf_counter()

        async def send_wrapper(message: Message) -> None:
            nonlocal status_code
            if message["type"] == "http.response.start":
                status_code = message["status"]
            await send(message)

        self.metrics.in_progress.inc()
        try:
            await self.app(scope, receive, send_wrapper)
        finally:
            self.metrics.in_progress.dec()
            elapsed = time.perf_counter() - start
            route_label = route_template(scope)
            method = scope["method"]
            self.metrics.requests.labels(method, route_label, str(status_code)).inc()
            self.metrics.latency.labels(method, route_label).observe(elapsed)
            if scope["path"] not in _QUIET_PATHS:
                logger.info(
                    "request",
                    extra={
                        "method": method,
                        "path": scope["path"],
                        "status": status_code,
                        "duration_ms": round(elapsed * 1000, 2),
                    },
                )
