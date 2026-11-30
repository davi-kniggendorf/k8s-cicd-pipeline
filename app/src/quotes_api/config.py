"""Runtime configuration loaded from environment variables."""

from __future__ import annotations

import os
from dataclasses import dataclass

_TRUE_VALUES = {"1", "true", "yes", "on"}


def _env_bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    if raw is None:
        return default
    return raw.strip().lower() in _TRUE_VALUES


def _env_int(name: str, default: int) -> int:
    raw = os.getenv(name)
    if raw is None or not raw.strip():
        return default
    return int(raw)


@dataclass(frozen=True)
class Settings:
    app_name: str = "quotes-api"
    environment: str = "local"
    log_level: str = "info"
    host: str = "0.0.0.0"
    port: int = 8000
    # Build metadata is baked into the image at build time (see Dockerfile build args).
    version: str = "0.0.0-dev"
    commit: str = "unknown"
    build_date: str = "unknown"
    # Synthetic CPU-bound endpoint used to demonstrate the HorizontalPodAutoscaler.
    work_endpoint_enabled: bool = True
    work_max_iterations: int = 500_000

    @classmethod
    def from_env(cls) -> Settings:
        return cls(
            app_name=os.getenv("APP_NAME", cls.app_name),
            environment=os.getenv("APP_ENV", cls.environment),
            log_level=os.getenv("LOG_LEVEL", cls.log_level).lower(),
            host=os.getenv("HOST", cls.host),
            port=_env_int("PORT", cls.port),
            version=os.getenv("APP_VERSION", cls.version),
            commit=os.getenv("APP_COMMIT", cls.commit),
            build_date=os.getenv("APP_BUILD_DATE", cls.build_date),
            work_endpoint_enabled=_env_bool("WORK_ENDPOINT_ENABLED", cls.work_endpoint_enabled),
            work_max_iterations=_env_int("WORK_MAX_ITERATIONS", cls.work_max_iterations),
        )
