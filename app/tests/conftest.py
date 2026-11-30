from __future__ import annotations

from collections.abc import Iterator

import pytest
from fastapi.testclient import TestClient

from quotes_api.config import Settings
from quotes_api.main import create_app


@pytest.fixture
def settings() -> Settings:
    return Settings(
        environment="test",
        version="1.2.3",
        commit="abc1234",
        build_date="2026-01-01T00:00:00Z",
        work_max_iterations=10_000,
    )


@pytest.fixture
def client(settings: Settings) -> Iterator[TestClient]:
    # Using the client as a context manager runs the lifespan (startup/shutdown).
    with TestClient(create_app(settings)) as test_client:
        yield test_client
