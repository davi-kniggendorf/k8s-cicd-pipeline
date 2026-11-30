# k8s-cicd-pipeline

**CI/CD pipeline with GitHub Actions, security scanning, Helm and Terraform.**

[![CI](https://github.com/davi-kniggendorf/k8s-cicd-pipeline/actions/workflows/ci.yml/badge.svg)](https://github.com/davi-kniggendorf/k8s-cicd-pipeline/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Python 3.13](https://img.shields.io/badge/python-3.13-3776AB?logo=python&logoColor=white)
![Kubernetes 1.35](https://img.shields.io/badge/kubernetes-1.35-326CE5?logo=kubernetes&logoColor=white)
![Helm 3](https://img.shields.io/badge/helm-3.18-0F1689?logo=helm&logoColor=white)
![Terraform 1.17](https://img.shields.io/badge/terraform-1.17-844FBA?logo=terraform&logoColor=white)
![Trivy](https://img.shields.io/badge/scanned%20with-Trivy-1904DA)

A complete, production-style delivery pipeline for a small containerized Python service:
lint and tests, a hardened multi-stage image, vulnerability scanning as a merge gate,
publishing to GitHub Container Registry, and an automated deployment with Helm to an
ephemeral Kubernetes cluster followed by smoke tests. Infrastructure for a VM-based
environment is described with a reusable Terraform module.

Everything the pipeline does can be reproduced on a laptop with `make`.

---

## Problem

Teams shipping containerized services often end up with pipelines that only build and push:

- vulnerable base images reach production because nothing blocks them;
- Kubernetes manifests are copy-pasted, unvalidated and run as root without probes or limits;
- "it worked on my machine" deployments, because the chart is never tested before release;
- infrastructure is created by hand and cannot be reviewed or reproduced.

## Solution

A single GitHub Actions workflow that treats quality, security and deployability as gates:

1. **Lint + unit tests** (ruff, pytest with a coverage floor) and **static checks**
   (hadolint, shellcheck, actionlint).
2. **Build** a small distroless image (114 MB, non-root, no shell) with BuildKit layer caching.
3. **Scan** it with Trivy: fixable CRITICAL/HIGH findings fail the build; results are uploaded
   as SARIF to GitHub code scanning.
4. **Push** to `ghcr.io` (only from `main` and version tags) with provenance and SBOM attestations.
5. **Deploy** with `helm upgrade --install --wait` to an ephemeral kind cluster created inside the
   runner, then run `helm test` and an HTTP smoke test against the release.
6. In parallel, **validate** the Helm chart (helm lint + kubeconform strict) and the Terraform
   code (fmt + validate).

The same chart runs locally on a 3-node kind cluster with metrics-server, so the
HorizontalPodAutoscaler, PodDisruptionBudget and probes can be demonstrated for real.

## Architecture

### Pipeline flow

```mermaid
flowchart LR
    trigger(["push / pull request"]) --> py["Lint + unit tests<br/>ruff, pytest"]
    trigger --> hd["Static checks<br/>hadolint, shellcheck,<br/>actionlint"]
    trigger --> helm["Helm lint<br/>+ kubeconform"]
    trigger --> tf["Terraform<br/>fmt + validate"]
    py --> build["Build image<br/>buildx + GHA cache"]
    hd --> build
    build --> scan{"Trivy: fixable<br/>CRITICAL/HIGH?"}
    scan -- "yes" --> fail(["pipeline fails"])
    scan -- "no" --> sarif["SARIF upload<br/>code scanning"]
    scan -- "no, main or tag" --> push["Push to GHCR<br/>provenance + SBOM"]
    scan -. "pull request:<br/>image artifact" .-> deploy
    push --> deploy["Ephemeral kind cluster<br/>kind load, helm upgrade<br/>--install --wait"]
    helm --> deploy
    deploy --> verify["helm test<br/>+ smoke test"]
```

### Runtime

```mermaid
flowchart LR
    client(["client / browser"]) -- "127.0.0.1:8090" --> nodeport["NodePort 30080<br/>kind port mapping"]
    subgraph ns["namespace quotes - Pod Security Standard: restricted"]
        svc["Service<br/>quotes-api"]
        subgraph pods["Pods spread across worker nodes"]
            pod1["quotes-api"]
            pod2["quotes-api"]
            podn["..."]
        end
        deploy["Deployment<br/>probes, read-only rootfs,<br/>zero-downtime rollout"]
        hpa["HPA<br/>2-6 replicas at 60% CPU"]
        pdb["PodDisruptionBudget<br/>minAvailable 1"]
    end
    nodeport --> svc
    svc --> pods
    deploy -- "manages" --> pods
    hpa -- "scales" --> deploy
    pdb -. "protects" .-> pods
    ms["metrics-server"] -- "pod CPU usage" --> hpa
    prom(["Prometheus, optional"]) -. "scrapes /metrics" .-> pods
```

The kind cluster has one control-plane and two worker nodes; pods are spread across workers
with a topology spread constraint. In a real environment the NodePort is replaced by the
optional Ingress (`ingress.enabled=true`).

## Stack

| Area | Tools |
| --- | --- |
| Application | Python 3.13, FastAPI, Uvicorn, prometheus-client |
| Quality | ruff (lint + format), pytest + coverage, hadolint, actionlint + shellcheck |
| Container | Multi-stage Dockerfile, `gcr.io/distroless/python3-debian13` (digest pinned), BuildKit |
| Security | Trivy (gate + SARIF), GitHub code scanning, provenance/SBOM attestations, Dependabot |
| CI/CD | GitHub Actions (SHA-pinned actions), GHCR, helm/kind-action |
| Kubernetes | Helm 3 chart, HPA (autoscaling/v2), PDB, kind, metrics-server, kubeconform |
| IaC | Terraform 1.17, DigitalOcean provider (VPC, droplet, firewall, project), terraform-docs |
| Docs | Playwright (headless screenshots), Mermaid |

## How to run

### Prerequisites

`docker` (with compose v2), `make`, `python3`, `kubectl`, `helm` 3 and
[`kind`](https://kind.sigs.k8s.io/) v0.33. Linters, Trivy, kubeconform and Terraform run from
pinned Docker images, so they do not need to be installed. Host ports used: `8001`
(docker compose) and `8090` (kind NodePort), both bound to `127.0.0.1`.

### Quick start (Kubernetes)

```bash
make up      # kind cluster (pinned node image) + metrics-server, build, kind load, helm install, tests
make demo    # pods/svc/hpa/pdb, API calls, 90s load test that makes the HPA scale out
make down    # delete the cluster
```

The API is then available at <http://127.0.0.1:8090> (Swagger UI at `/docs`).
`make up` uses a dedicated kubeconfig (`.kube/config`, gitignored), so your
`~/.kube/config` is never modified.

### Without Kubernetes

```bash
make compose-up      # http://127.0.0.1:8001 (read-only rootfs, no capabilities, non-root)
make compose-smoke   # run the smoke test against it
make compose-down
```

### Reproduce the CI pipeline locally

```bash
make ci   # lint + test + build + scan + helm-validate + tf-validate
```

| Target | What it does |
| --- | --- |
| `make lint` | ruff, hadolint, shellcheck, actionlint, helm lint, terraform fmt |
| `make test` | pytest with coverage (fails under 90%) |
| `make build` | build the image with version, commit and build date baked in |
| `make scan` | Trivy gate: fail on fixable CRITICAL/HIGH, print a summary of all findings |
| `make sbom` | CycloneDX SBOM of the image in `.artifacts/` |
| `make helm-validate` | helm lint `--strict` + `helm template` piped into kubeconform `-strict` for every values file |
| `make tf-validate` | `terraform fmt -check -recursive`, `init -backend=false`, `validate` |
| `make tf-docs` | regenerate Terraform input/output tables with terraform-docs |
| `make cluster` / `make deploy` | create the kind cluster / build, `kind load` and `helm upgrade --install` |
| `make smoke-test` / `make load-test` | HTTP smoke test / CPU load against the cluster |
| `make screenshots` | capture real command output and render the PNGs below with Playwright |
| `make clean` | remove the cluster, local images, caches and generated files of this project |

## Screenshots

All screenshots are generated by `make screenshots` from real runs (`scripts/screenshots/`).

**Swagger UI served from the kind cluster, and a live call to `/version`**

![Swagger UI](docs/screenshots/swagger-ui.png)
![Live response](docs/screenshots/swagger-live-response.png)

**Workload resources: pods spread over two workers, Service, HPA with real CPU metrics, PDB**

![kubectl get pods,svc,hpa,pdb](docs/screenshots/kubectl-resources.png)

**HPA scaling from 2 to 6 replicas under load**

![HPA autoscaling](docs/screenshots/hpa-autoscaling.png)

**Post-deploy verification: `helm test` and the smoke test**

![helm test and smoke test](docs/screenshots/helm-test-smoke.png)

**Image security: 114 MB, UID 65532, no shell, Trivy gate**

![Image security](docs/screenshots/image-security.png)

**Quality gates and IaC validation**

![Quality gates](docs/screenshots/quality-gates.png)
![IaC validation](docs/screenshots/iac-validation.png)

**GitHub Actions run: all six jobs green, from lint to deploy on kind**

![GitHub Actions run](docs/screenshots/github-actions-run.png)

## Project structure

```text
.
├── .github/
│   ├── dependabot.yml             # weekly updates: actions, pip, docker, terraform
│   └── workflows/ci.yml           # the pipeline
├── app/                           # FastAPI service
│   ├── src/quotes_api/            # app factory, metrics middleware, JSON logging, probe CLI
│   ├── tests/                     # pytest suite (97% coverage)
│   ├── requirements.txt           # pinned runtime deps
│   └── requirements-dev.txt       # pinned dev/CI deps
├── charts/quotes-api/             # Helm chart (+ ci/ values used for validation)
├── deploy/kind/                   # kind cluster config, PSS namespace, metrics-server, values
├── docs/screenshots/              # README images
├── scripts/                       # smoke test, load test, Trivy scan, demo, screenshot tooling
├── terraform/
│   ├── modules/digitalocean-droplet/   # reusable module (VPC, droplet, firewall, project)
│   └── examples/basic/                 # root configuration using the module
├── Dockerfile                     # multi-stage, distroless, non-root
├── docker-compose.yml             # local run without Kubernetes (port 8001)
└── Makefile                       # every CI stage, reproducible locally
```

## Pipeline stages

| Job | Runs on | Steps | Local equivalent |
| --- | --- | --- | --- |
| `python` | every event | ruff check, ruff format --check, pytest (coverage >= 90%) | `make lint-python test` |
| `static` | every event | hadolint, shellcheck, actionlint | `make lint-docker lint-shell lint-actions` |
| `helm` | every event | helm lint --strict, kubeconform -strict for 4 values sets | `make helm-validate` |
| `terraform` | every event | fmt -check -recursive, init -backend=false, validate | `make tf-validate` |
| `image` | after `python` + `static` | buildx build (GHA cache), Trivy SARIF + upload, Trivy gate, push to GHCR on `main`/`v*.*.*` with provenance + SBOM | `make build scan` |
| `deploy` | after `image` + `helm` | pull from GHCR (or PR artifact), kind cluster, `kind load`, `helm upgrade --install --wait`, `helm test`, smoke test | `make up` |

Image tags: `sha-<short-sha>` on every build, `latest` on `main`, `X.Y.Z` and `X.Y` on
version tags. The deploy job always uses the immutable `sha-` tag and checks that the running
pods report that exact commit on `/version`.

Workflow hygiene: every action is pinned to a full commit SHA, `GITHUB_TOKEN` is read-only by
default and each job requests only what it needs (`packages: write` and `security-events: write`
for the image job, `packages: read` for deploy), `persist-credentials: false` on checkout,
concurrency cancels superseded PR runs, and fork PRs skip the SARIF upload.

## Security

- **Image:** distroless runtime with no shell or package manager, numeric non-root UID 65532,
  bytecode pre-compiled so the root filesystem can be read-only, base images pinned by digest,
  all Python dependencies pinned (direct and transitive), binary wheels only.
- **Scanning:** Trivy fails the pipeline on any fixable CRITICAL/HIGH vulnerability. Current
  result: **0 fixable vulnerabilities of any severity**; the remaining findings are Debian base
  packages with no upstream fix yet, which the gate deliberately ignores (`--ignore-unfixed`)
  and which disappear as the digest-pinned base is bumped by Dependabot.
- **Kubernetes:** the namespace enforces the `restricted` Pod Security Standard; pods run with
  `runAsNonRoot`, `readOnlyRootFilesystem`, `allowPrivilegeEscalation: false`, all capabilities
  dropped, `seccompProfile: RuntimeDefault`, no service account token and no service links.
  A writable `/tmp` is a size-limited `emptyDir`. An optional NetworkPolicy restricts ingress.
- **Availability:** startup, liveness and readiness probes, `preStop` sleep (native action, no
  shell needed) plus readiness failing on shutdown for zero-downtime rollouts, `maxUnavailable: 0`,
  PDB with `unhealthyPodEvictionPolicy: AlwaysAllow`, topology spread across nodes.
- **Secrets:** none are needed or committed. `.env.example` documents optional settings,
  Terraform reads `DIGITALOCEAN_TOKEN` from the environment and `*.tfvars` are gitignored.

## Helm chart values

Full documentation is inline in [`charts/quotes-api/values.yaml`](charts/quotes-api/values.yaml).

| Key | Default | Description |
| --- | --- | --- |
| `image.repository` | `ghcr.io/davi-kniggendorf/k8s-cicd-pipeline` | Image repository |
| `image.tag` / `image.digest` | `""` (appVersion) / `""` | Tag, or an immutable digest that takes precedence |
| `replicaCount` | `2` | Replicas when autoscaling is disabled |
| `autoscaling.enabled` | `true` | Create an HPA (autoscaling/v2) |
| `autoscaling.minReplicas` / `maxReplicas` | `2` / `6` | Replica range |
| `autoscaling.targetCPUUtilizationPercentage` | `60` | CPU target (percentage of requests) |
| `autoscaling.behavior` | fast scale-up, 60s scale-down window | Scaling policies |
| `podDisruptionBudget.enabled` / `minAvailable` | `true` / `1` | PDB (only rendered with 2+ guaranteed replicas) |
| `resources` | requests `50m`/`64Mi`, limits `500m`/`256Mi` | Container resources |
| `probes.startup/liveness/readiness` | `/healthz`, `/healthz`, `/readyz` | Probe paths and timings |
| `podSecurityContext` / `securityContext` | restricted profile | UID 65532, read-only rootfs, drop ALL, seccomp |
| `service.type` / `service.port` / `service.nodePort` | `ClusterIP` / `80` / `null` | Service exposure |
| `ingress.enabled` | `false` | Optional Ingress (className, hosts, TLS) |
| `networkPolicy.enabled` | `false` | Restrict ingress to listed peers |
| `topologySpread.enabled` | `true` | Spread replicas across nodes (soft) |
| `preStopSleepSeconds` | `5` | Delay before SIGTERM so endpoints drain |
| `config.environment` / `config.logLevel` | `production` / `info` | App settings (env vars) |
| `config.workEndpointEnabled` | `true` | Synthetic CPU endpoint for the autoscaling demo |
| `metrics.scrapeAnnotations` | `true` | `prometheus.io/*` pod annotations |
| `tests.enabled` | `true` | `helm test` hook that calls the Service from inside the cluster |

`charts/quotes-api/ci/*.yaml` enable every optional template (Ingress with TLS,
NetworkPolicy, memory-based HPA, digest pinning, fixed replicas) so CI validates them all.

## Terraform

[`terraform/modules/digitalocean-droplet`](terraform/modules/digitalocean-droplet) provisions a
VPC, a droplet attached to it (SSH keys referenced by name, monitoring agent, cloud-init), a
cloud firewall (SSH only from an allow-list, configurable public ports, intra-VPC traffic) and,
optionally, a reserved IP and a project. Inputs are typed and validated (for example, SSH open to
`0.0.0.0/0` or a non-RFC 1918 VPC range is rejected). Input and output tables are generated
with terraform-docs in the module README.

[`terraform/examples/basic`](terraform/examples/basic) is a root configuration with the provider
pinned exactly, a lock file, a commented remote-state backend and a `terraform.tfvars.example`.

This repository only validates the Terraform code (`terraform fmt -check`,
`terraform init -backend=false`, `terraform validate`), locally and in CI. No plan or apply is
ever executed and no cloud credentials are used.

## Application endpoints

| Endpoint | Purpose |
| --- | --- |
| `GET /api/v1/quotes?author=&tag=&limit=` | List and filter quotes |
| `GET /api/v1/quotes/random` | Random quote |
| `GET /api/v1/quotes/{id}` | Quote by id (404 if missing) |
| `GET /api/v1/work?iterations=` | Synthetic CPU work used to trigger the HPA (bounded, can be disabled) |
| `GET /healthz` / `GET /readyz` | Liveness / readiness (readiness fails during shutdown) |
| `GET /metrics` | Prometheus metrics: request count/latency by route template, in-flight requests, build info |
| `GET /version` | Version, commit and build date baked into the image at build time |
| `GET /docs` | Swagger UI |

## License

[MIT](LICENSE)
