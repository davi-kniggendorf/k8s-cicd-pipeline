"""FastAPI application factory and HTTP endpoints."""

# No `from __future__ import annotations` here: FastAPI resolves endpoint annotations at
# runtime and some of them reference values local to create_app().
import hashlib
import platform
import random
import time
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Annotated

from fastapi import FastAPI, HTTPException, Query, Request, Response, status
from fastapi.responses import JSONResponse
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from pydantic import BaseModel

from quotes_api.config import Settings
from quotes_api.metrics import Metrics, PrometheusMiddleware
from quotes_api.quotes import QUOTES, Quote, get_quote, search_quotes

# random.choice is fine here: quote selection is not security sensitive.
_rng = random.Random()  # noqa: S311


class Status(BaseModel):
    status: str


class BuildInfo(BaseModel):
    name: str
    version: str
    commit: str
    build_date: str
    environment: str
    python: str


class WorkResult(BaseModel):
    iterations: int
    digest: str
    duration_ms: float


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    metrics = Metrics(settings)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.ready = True
        yield
        # Fail readiness first so the Service stops routing traffic during shutdown.
        app.state.ready = False

    app = FastAPI(
        title="Quotes API",
        summary="Tiny stateless service used to demonstrate a production-grade CI/CD pipeline.",
        version=settings.version,
        lifespan=lifespan,
        openapi_tags=[
            {"name": "quotes", "description": "Business endpoints."},
            {"name": "operations", "description": "Health, readiness, metrics and build info."},
            {"name": "demo", "description": "Synthetic load used to exercise autoscaling."},
        ],
    )
    app.state.ready = False
    app.state.settings = settings
    app.add_middleware(PrometheusMiddleware, metrics=metrics)

    @app.get("/", tags=["operations"], summary="Service index")
    def index() -> dict[str, str]:
        return {
            "service": settings.app_name,
            "version": settings.version,
            "docs": "/docs",
            "health": "/healthz",
        }

    @app.get("/healthz", tags=["operations"], summary="Liveness probe")
    def healthz() -> Status:
        return Status(status="ok")

    @app.get(
        "/readyz",
        tags=["operations"],
        summary="Readiness probe",
        responses={503: {"model": Status, "description": "Not ready to receive traffic"}},
    )
    def readyz(request: Request) -> Response:
        if not request.app.state.ready:
            return JSONResponse(
                {"status": "not ready"}, status_code=status.HTTP_503_SERVICE_UNAVAILABLE
            )
        return JSONResponse({"status": "ready"})

    @app.get("/version", tags=["operations"], summary="Build information")
    def version() -> BuildInfo:
        return BuildInfo(
            name=settings.app_name,
            version=settings.version,
            commit=settings.commit,
            build_date=settings.build_date,
            environment=settings.environment,
            python=platform.python_version(),
        )

    @app.get("/metrics", tags=["operations"], summary="Prometheus metrics")
    def prometheus_metrics() -> Response:
        return Response(generate_latest(metrics.registry), media_type=CONTENT_TYPE_LATEST)

    @app.get("/api/v1/quotes", tags=["quotes"], summary="List quotes")
    def list_quotes(
        author: Annotated[str | None, Query(max_length=64)] = None,
        tag: Annotated[str | None, Query(max_length=32)] = None,
        limit: Annotated[int, Query(ge=1, le=100)] = 20,
    ) -> list[Quote]:
        results = search_quotes(author=author, tag=tag)[:limit]
        metrics.quotes_served.labels("list").inc(len(results))
        return results

    @app.get("/api/v1/quotes/random", tags=["quotes"], summary="Get a random quote")
    def random_quote() -> Quote:
        metrics.quotes_served.labels("random").inc()
        return _rng.choice(QUOTES)

    @app.get(
        "/api/v1/quotes/{quote_id}",
        tags=["quotes"],
        summary="Get a quote by id",
        responses={404: {"description": "Quote not found"}},
    )
    def quote_by_id(quote_id: int) -> Quote:
        quote = get_quote(quote_id)
        if quote is None:
            raise HTTPException(status_code=404, detail=f"quote {quote_id} not found")
        metrics.quotes_served.labels("by_id").inc()
        return quote

    if settings.work_endpoint_enabled:

        @app.get(
            "/api/v1/work",
            tags=["demo"],
            summary="Burn CPU with iterated SHA-256 (autoscaling demo)",
        )
        def work(
            iterations: Annotated[int, Query(ge=1, le=settings.work_max_iterations)] = 50_000,
        ) -> WorkResult:
            # Sync handler: FastAPI runs it in a worker thread, so the event loop stays free.
            start = time.perf_counter()
            digest = b"quotes-api"
            for _ in range(iterations):
                digest = hashlib.sha256(digest).digest()
            return WorkResult(
                iterations=iterations,
                digest=digest.hex(),
                duration_ms=round((time.perf_counter() - start) * 1000, 2),
            )

    return app
