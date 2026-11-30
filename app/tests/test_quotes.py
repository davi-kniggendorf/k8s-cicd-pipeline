from __future__ import annotations

from dataclasses import replace

from fastapi.testclient import TestClient

from quotes_api.config import Settings
from quotes_api.main import create_app
from quotes_api.quotes import QUOTES


def test_list_quotes_default_limit(client: TestClient) -> None:
    response = client.get("/api/v1/quotes")
    assert response.status_code == 200
    assert len(response.json()) == len(QUOTES)


def test_list_quotes_filters_by_author_case_insensitive(client: TestClient) -> None:
    body = client.get("/api/v1/quotes", params={"author": "dijkstra"}).json()
    assert body
    assert all("Dijkstra" in quote["author"] for quote in body)


def test_list_quotes_filters_by_tag_and_limit(client: TestClient) -> None:
    body = client.get("/api/v1/quotes", params={"tag": "design", "limit": 2}).json()
    assert len(body) == 2
    assert all("design" in quote["tags"] for quote in body)


def test_list_quotes_rejects_invalid_limit(client: TestClient) -> None:
    assert client.get("/api/v1/quotes", params={"limit": 0}).status_code == 422


def test_random_quote_is_from_catalogue(client: TestClient) -> None:
    body = client.get("/api/v1/quotes/random").json()
    assert body["id"] in {quote.id for quote in QUOTES}


def test_quote_by_id(client: TestClient) -> None:
    response = client.get("/api/v1/quotes/1")
    assert response.status_code == 200
    assert response.json()["author"] == "Edsger W. Dijkstra"


def test_quote_by_id_not_found(client: TestClient) -> None:
    response = client.get("/api/v1/quotes/9999")
    assert response.status_code == 404
    assert "not found" in response.json()["detail"]


def test_work_endpoint_is_deterministic(client: TestClient) -> None:
    first = client.get("/api/v1/work", params={"iterations": 100}).json()
    second = client.get("/api/v1/work", params={"iterations": 100}).json()
    assert first["iterations"] == 100
    assert first["digest"] == second["digest"]
    assert len(first["digest"]) == 64


def test_work_endpoint_enforces_upper_bound(client: TestClient) -> None:
    assert client.get("/api/v1/work", params={"iterations": 10_001}).status_code == 422


def test_work_endpoint_can_be_disabled(settings: Settings) -> None:
    disabled = replace(settings, work_endpoint_enabled=False)
    with TestClient(create_app(disabled)) as client:
        assert client.get("/api/v1/work").status_code == 404
