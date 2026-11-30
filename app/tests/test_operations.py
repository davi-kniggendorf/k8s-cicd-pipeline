from __future__ import annotations

import json
import logging
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
from fastapi.testclient import TestClient

from quotes_api import healthcheck
from quotes_api.config import Settings
from quotes_api.logging_config import JsonFormatter, configure_logging
from quotes_api.main import create_app


def test_index(client: TestClient) -> None:
    response = client.get("/")
    assert response.status_code == 200
    assert response.json()["docs"] == "/docs"


def test_healthz(client: TestClient) -> None:
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_readyz_when_started(client: TestClient) -> None:
    response = client.get("/readyz")
    assert response.status_code == 200
    assert response.json() == {"status": "ready"}


def test_readyz_before_startup(settings: Settings) -> None:
    # Without the context manager the lifespan never runs, so the app is not ready.
    response = TestClient(create_app(settings)).get("/readyz")
    assert response.status_code == 503
    assert response.json() == {"status": "not ready"}


def test_version_exposes_build_metadata(client: TestClient) -> None:
    body = client.get("/version").json()
    assert body["version"] == "1.2.3"
    assert body["commit"] == "abc1234"
    assert body["build_date"] == "2026-01-01T00:00:00Z"
    assert body["environment"] == "test"
    assert body["python"]


def test_metrics_are_exposed_with_route_templates(client: TestClient) -> None:
    client.get("/api/v1/quotes/1")
    client.get("/does-not-exist")
    client.get("/docs")
    client.post("/api/v1/quotes/1")
    response = client.get("/metrics")
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/plain")
    text = response.text
    assert 'app_build_info{build_date="2026-01-01T00:00:00Z"' in text
    assert 'route="/api/v1/quotes/{quote_id}"' in text
    assert 'route="unmatched"' in text
    assert 'route="/docs"' in text
    assert 'method="POST",route="/api/v1/quotes/{quote_id}",status="405"' in text
    assert "http_request_duration_seconds_bucket" in text
    assert "quotes_served_total" in text


def test_openapi_document(client: TestClient) -> None:
    spec = client.get("/openapi.json").json()
    assert spec["info"]["title"] == "Quotes API"
    assert "/api/v1/quotes/random" in spec["paths"]


def test_settings_from_env(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("APP_VERSION", "9.9.9")
    monkeypatch.setenv("PORT", "9000")
    monkeypatch.setenv("LOG_LEVEL", "DEBUG")
    monkeypatch.setenv("WORK_ENDPOINT_ENABLED", "false")
    settings = Settings.from_env()
    assert settings.version == "9.9.9"
    assert settings.port == 9000
    assert settings.log_level == "debug"
    assert settings.work_endpoint_enabled is False


def test_settings_defaults_on_empty_values(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("PORT", "")
    monkeypatch.delenv("WORK_ENDPOINT_ENABLED", raising=False)
    settings = Settings.from_env()
    assert settings.port == 8000
    assert settings.work_endpoint_enabled is True


def test_json_formatter_includes_extra_fields() -> None:
    record = logging.makeLogRecord({"msg": "hello", "levelname": "INFO", "status": 200})
    payload = json.loads(JsonFormatter().format(record))
    assert payload["msg"] == "hello"
    assert payload["status"] == 200


def test_configure_logging_sets_json_handler() -> None:
    configure_logging("warning")
    root = logging.getLogger()
    assert root.level == logging.WARNING
    assert isinstance(root.handlers[0].formatter, JsonFormatter)


def test_healthcheck_rejects_non_http_scheme() -> None:
    assert healthcheck.main(["file:///etc/passwd"]) == 1


def test_healthcheck_reports_unreachable_endpoint() -> None:
    assert healthcheck.main(["http://127.0.0.1:9/healthz"]) == 1


def test_healthcheck_succeeds_against_live_server() -> None:
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            self.send_response(200)
            self.end_headers()

        def log_message(self, *args: object) -> None:
            pass

    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        url = f"http://127.0.0.1:{server.server_address[1]}/healthz"
        assert healthcheck.main([url]) == 0
    finally:
        server.shutdown()
        server.server_close()
