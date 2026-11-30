# Builder and runtime must share the same Python minor version (3.13): dependencies are
# installed here and copied into the distroless image, which ships Debian 13's Python 3.13.
ARG PYTHON_BUILDER_IMAGE=python:3.13.18-slim-trixie@sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7
ARG RUNTIME_IMAGE=gcr.io/distroless/python3-debian13:nonroot@sha256:72de1dda9d4c52c370e2ef2d93c28e3e1a8193c92058b7dfa42bace38a83d114

# ---------------------------------------------------------------------------
# Builder: resolve and install pinned dependencies into an isolated prefix.
# ---------------------------------------------------------------------------
FROM ${PYTHON_BUILDER_IMAGE} AS builder

ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PYTHONDONTWRITEBYTECODE=1

WORKDIR /build

COPY app/requirements.txt .
# Binary wheels only: no compiler toolchain is needed and builds stay reproducible.
RUN pip install --only-binary=:all: --no-compile --target /opt/deps -r requirements.txt \
    && rm -rf /opt/deps/bin

COPY app/src/ /opt/app/
# Pre-compile bytecode so the read-only runtime never needs to write .pyc files.
RUN python -m compileall -q -j 0 /opt/deps /opt/app

# ---------------------------------------------------------------------------
# Runtime: distroless, no shell or package manager, non-root numeric UID.
# ---------------------------------------------------------------------------
FROM ${RUNTIME_IMAGE} AS runtime

ARG VERSION=0.0.0-dev
ARG COMMIT=unknown
ARG BUILD_DATE=unknown

LABEL org.opencontainers.image.title="quotes-api" \
      org.opencontainers.image.description="Demo FastAPI service for the k8s-cicd-pipeline project" \
      org.opencontainers.image.source="https://github.com/davi-kniggendorf/k8s-cicd-pipeline" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${COMMIT}" \
      org.opencontainers.image.created="${BUILD_DATE}"

ENV PYTHONPATH=/opt/app:/opt/deps \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PORT=8000 \
    APP_VERSION=${VERSION} \
    APP_COMMIT=${COMMIT} \
    APP_BUILD_DATE=${BUILD_DATE}

COPY --from=builder --chown=0:0 /opt/deps /opt/deps
COPY --from=builder --chown=0:0 /opt/app /opt/app

# 65532 is the distroless "nonroot" user; numeric so runAsNonRoot can be verified by kubelet.
USER 65532:65532
WORKDIR /opt/app
EXPOSE 8000

HEALTHCHECK --interval=15s --timeout=3s --start-period=5s --retries=3 \
    CMD ["/usr/bin/python3", "-m", "quotes_api.healthcheck"]

ENTRYPOINT ["/usr/bin/python3", "-m", "quotes_api"]
