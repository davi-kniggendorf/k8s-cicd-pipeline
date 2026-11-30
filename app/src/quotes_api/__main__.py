"""Container entrypoint: `python -m quotes_api`."""

from __future__ import annotations

import uvicorn

from quotes_api.config import Settings
from quotes_api.logging_config import configure_logging
from quotes_api.main import create_app


def main() -> None:
    settings = Settings.from_env()
    configure_logging(settings.log_level)
    uvicorn.run(
        create_app(settings),
        host=settings.host,
        port=settings.port,
        log_config=None,
        access_log=False,
        server_header=False,
        timeout_graceful_shutdown=20,
    )


if __name__ == "__main__":
    main()
