# k8s-cicd-pipeline - local developer workflow.
# Every CI stage can be reproduced here. Linters and scanners run from pinned Docker
# images, so only docker, kind, kubectl, helm, python3 and make are required on the host.

SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory

# ---------------------------------------------------------------------------
# Project settings
# ---------------------------------------------------------------------------
PROJECT     := k8s-cicd-pipeline
IMAGE       ?= ghcr.io/davi-kniggendorf/k8s-cicd-pipeline
GIT_SHA     := $(shell git rev-parse --short=7 HEAD 2>/dev/null || echo dev)
TAG         ?= $(GIT_SHA)
VERSION     ?= $(shell git describe --tags --always --dirty 2>/dev/null || echo 0.1.0-dev)
# Commit timestamp keeps the build reproducible (and cache friendly); falls back to now.
BUILD_DATE  ?= $(shell git show -s --format=%cI HEAD 2>/dev/null || date -u +%Y-%m-%dT%H:%M:%SZ)

CHART       := charts/quotes-api
RELEASE     := quotes-api
NAMESPACE   := quotes
APP_URL     := http://127.0.0.1:8090
COMPOSE_URL := http://127.0.0.1:8001

# ---------------------------------------------------------------------------
# Local Kubernetes (kind). A dedicated kubeconfig keeps ~/.kube/config untouched.
# ---------------------------------------------------------------------------
KIND            ?= kind
KIND_CLUSTER    := $(PROJECT)
KIND_NODE_IMAGE := kindest/node:v1.35.8@sha256:07b2536e30b803ed61d1677a79df6115f798ce64c80f9e22f6ed45afd09323c0
KUBE_VERSION    := 1.35.8
export KUBECONFIG := $(CURDIR)/.kube/config

# ---------------------------------------------------------------------------
# Pinned tool images
# ---------------------------------------------------------------------------
HADOLINT_IMAGE       := hadolint/hadolint:v2.15.1
ACTIONLINT_IMAGE     := rhysd/actionlint:1.7.12
KUBECONFORM_IMAGE    := ghcr.io/yannh/kubeconform:v0.8.0
TRIVY_IMAGE          := aquasec/trivy:0.76.2
TERRAFORM_IMAGE      := hashicorp/terraform:1.17.2
TERRAFORM_DOCS_IMAGE := quay.io/terraform-docs/terraform-docs:0.25.1

UID := $(shell id -u)
GID := $(shell id -g)

VENV        := .venv
PYTHON      ?= python3
VENV_STAMP  := $(VENV)/.installed
PYTEST_ARGS ?=

TRIVY := docker run --rm \
	-v /var/run/docker.sock:/var/run/docker.sock \
	-v $(PROJECT)-trivy-cache:/root/.cache/trivy \
	$(TRIVY_IMAGE)

# Runs as the host user so .terraform/ and lock files are not owned by root.
TERRAFORM := docker run --rm --user $(UID):$(GID) \
	-e HOME=/tmp -e TF_IN_AUTOMATION=1 -e TF_PLUGIN_CACHE_DIR=/cache \
	-v $(CURDIR)/terraform:/workspace -v $(CURDIR)/.cache/terraform:/cache \
	-w /workspace $(TERRAFORM_IMAGE)

TF_DIRS := modules/digitalocean-droplet examples/basic

.PHONY: help
help: ## Show available targets
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage: make <target>\n"} \
		/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) } \
		/^[a-zA-Z0-9_-]+:.*##/ { printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

##@ Quick start
.PHONY: up down demo
up: cluster deploy ## Create the kind cluster and deploy the app (cluster + deploy)

down: compose-down ## Delete the kind cluster and stop the compose stack
	@if $(KIND) get clusters 2>/dev/null | grep -qx '$(KIND_CLUSTER)'; then \
		$(KIND) delete cluster --name $(KIND_CLUSTER) --kubeconfig $(KUBECONFIG); \
	else echo "kind cluster $(KIND_CLUSTER) not found"; fi
	@rm -f $(KUBECONFIG)

demo: ## Show cluster resources, call the app and run a short load to trigger the HPA
	@NAMESPACE=$(NAMESPACE) RELEASE=$(RELEASE) APP_URL=$(APP_URL) ./scripts/demo.sh

##@ Quality gates (same as CI)
.PHONY: ci lint lint-python lint-docker lint-shell lint-actions test
ci: lint test build scan helm-validate tf-validate ## Run every CI stage locally

lint: lint-python lint-docker lint-shell lint-actions helm-lint tf-fmt ## Run all linters

lint-python: $(VENV_STAMP) ## Ruff lint + format check
	cd app && ../$(VENV)/bin/ruff check . && ../$(VENV)/bin/ruff format --check .

lint-docker: ## Lint the Dockerfile with hadolint
	docker run --rm -v $(CURDIR):/src:ro -w /src $(HADOLINT_IMAGE) hadolint --config .hadolint.yaml Dockerfile
	@echo "hadolint: no findings"

lint-shell: ## Lint shell scripts with shellcheck
	docker run --rm -v $(CURDIR):/repo:ro -w /repo --entrypoint shellcheck $(ACTIONLINT_IMAGE) \
		scripts/*.sh scripts/screenshots/*.sh
	@echo "shellcheck: no findings"

lint-actions: ## Lint GitHub Actions workflows with actionlint (+ shellcheck)
	docker run --rm -v $(CURDIR):/repo:ro -w /repo $(ACTIONLINT_IMAGE) -color
	@echo "actionlint: no findings"

test: $(VENV_STAMP) ## Run unit tests with coverage
	cd app && ../$(VENV)/bin/pytest $(PYTEST_ARGS)

$(VENV_STAMP): app/requirements.txt app/requirements-dev.txt
	$(PYTHON) -m venv $(VENV)
	$(VENV)/bin/pip install --quiet --disable-pip-version-check -r app/requirements-dev.txt
	@touch $@

##@ Container image
.PHONY: build scan sbom run
build: ## Build the container image
	docker build \
		--build-arg VERSION=$(VERSION) \
		--build-arg COMMIT=$(GIT_SHA) \
		--build-arg BUILD_DATE=$(BUILD_DATE) \
		-t $(IMAGE):$(TAG) .
	@docker image inspect $(IMAGE):$(TAG) \
		--format 'Built {{index .RepoTags 0}}  size={{.Size}} bytes  user={{.Config.User}}'

scan: ## Trivy scan: fail on fixable CRITICAL/HIGH vulnerabilities (same policy as CI)
	TRIVY_IMAGE=$(TRIVY_IMAGE) TRIVY_CACHE_VOLUME=$(PROJECT)-trivy-cache ./scripts/scan.sh $(IMAGE):$(TAG)

sbom: ## Generate a CycloneDX SBOM for the image (.artifacts/sbom.cdx.json)
	@mkdir -p .artifacts
	$(TRIVY) image --quiet --format cyclonedx $(IMAGE):$(TAG) > .artifacts/sbom.cdx.json
	@echo "SBOM written to .artifacts/sbom.cdx.json"

##@ Local run without Kubernetes (docker compose, port 8001)
.PHONY: compose-up compose-down compose-smoke
compose-up: ## Build and start the app with docker compose on 127.0.0.1:8001
	VERSION=$(VERSION) COMMIT=$(GIT_SHA) BUILD_DATE=$(BUILD_DATE) TAG=$(TAG) \
		docker compose up -d --build --wait
	@echo "App running at $(COMPOSE_URL)  (docs: $(COMPOSE_URL)/docs)"

compose-down: ## Stop the compose stack
	docker compose down --remove-orphans

compose-smoke: ## Smoke test the compose stack
	BASE_URL=$(COMPOSE_URL) EXPECTED_COMMIT=$(GIT_SHA) ./scripts/smoke-test.sh

##@ Kubernetes
.PHONY: cluster deploy smoke-test load-test helm-lint helm-validate status
cluster: ## Create the kind cluster (pinned node image) with metrics-server
	@mkdir -p $(dir $(KUBECONFIG))
	@if $(KIND) get clusters 2>/dev/null | grep -qx '$(KIND_CLUSTER)'; then \
		echo "kind cluster $(KIND_CLUSTER) already exists"; \
		$(KIND) export kubeconfig --name $(KIND_CLUSTER) --kubeconfig $(KUBECONFIG); \
	else \
		$(KIND) create cluster --name $(KIND_CLUSTER) --image $(KIND_NODE_IMAGE) \
			--config deploy/kind/cluster.yaml --kubeconfig $(KUBECONFIG) --wait 120s; \
	fi
	kubectl apply -k deploy/kind/metrics-server
	kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s
	kubectl wait --for=condition=Available apiservice/v1beta1.metrics.k8s.io --timeout=120s
	@kubectl get nodes -o wide

deploy: build ## Build, load the image into kind and helm upgrade --install
	@$(KIND) get clusters 2>/dev/null | grep -qx '$(KIND_CLUSTER)' || { echo "Run 'make cluster' first"; exit 1; }
	$(KIND) load docker-image $(IMAGE):$(TAG) --name $(KIND_CLUSTER)
	kubectl apply -f deploy/kind/namespace.yaml
	helm upgrade --install $(RELEASE) $(CHART) \
		--namespace $(NAMESPACE) \
		-f deploy/kind/values-kind.yaml \
		--set image.tag=$(TAG) \
		--set-string podAnnotations.$(PROJECT)/image-id=$$(docker image inspect $(IMAGE):$(TAG) --format '{{.Id}}' | cut -c8-19) \
		--wait --timeout 5m
	kubectl -n $(NAMESPACE) rollout status deployment/$(RELEASE) --timeout=120s
	helm test $(RELEASE) -n $(NAMESPACE) --logs
	@kubectl -n $(NAMESPACE) delete pod -l app.kubernetes.io/component=test --ignore-not-found >/dev/null
	@$(MAKE) smoke-test

smoke-test: ## Smoke test the app running in kind (http://127.0.0.1:8090)
	BASE_URL=$(APP_URL) EXPECTED_COMMIT=$(GIT_SHA) EXPECTED_ENV=kind ./scripts/smoke-test.sh

load-test: ## Generate CPU load for 90s to make the HPA scale out
	$(PYTHON) scripts/load-test.py --url $(APP_URL) --duration 90 --concurrency 16

status: ## Show pods, services, HPA and PDB
	kubectl -n $(NAMESPACE) get pods,svc,hpa,pdb -o wide

helm-lint: ## helm lint --strict with every values file
	helm lint --strict $(CHART)
	@for f in $(CHART)/ci/*.yaml deploy/kind/values-kind.yaml; do \
		echo "==> helm lint --strict -f $$f"; helm lint --strict $(CHART) -f $$f >/dev/null; done
	@echo "helm lint: all values files passed"

helm-validate: helm-lint ## Render the chart and validate it with kubeconform (strict)
	@for f in "" $(CHART)/ci/*.yaml deploy/kind/values-kind.yaml; do \
		echo "==> kubeconform: $${f:-default values}"; \
		helm template $(RELEASE) $(CHART) -n $(NAMESPACE) $${f:+-f $$f} \
			| docker run --rm -i $(KUBECONFORM_IMAGE) -strict -summary \
				-kubernetes-version $(KUBE_VERSION) -; \
	done

##@ Terraform (validation only, never plan/apply)
.PHONY: tf-fmt tf-validate tf-docs
tf-fmt: ## terraform fmt -check -recursive
	@mkdir -p .cache/terraform
	$(TERRAFORM) fmt -check -recursive -diff
	@echo "terraform fmt: all files formatted"

tf-validate: tf-fmt ## terraform init -backend=false + validate (module and example)
	@for d in $(TF_DIRS); do \
		echo "==> terraform validate $$d"; \
		$(TERRAFORM) -chdir=$$d init -backend=false -input=false -no-color >/dev/null; \
		$(TERRAFORM) -chdir=$$d validate -no-color; \
	done

tf-docs: ## Regenerate the inputs/outputs tables in the Terraform READMEs
	@for d in $(TF_DIRS); do \
		docker run --rm --user $(UID):$(GID) -v $(CURDIR)/terraform:/terraform \
			$(TERRAFORM_DOCS_IMAGE) markdown table --output-file README.md \
			--output-mode inject /terraform/$$d; \
	done

##@ Documentation
.PHONY: screenshots
screenshots: ## Capture real command outputs and render PNGs with Playwright (cluster must be up)
	@NAMESPACE=$(NAMESPACE) RELEASE=$(RELEASE) APP_URL=$(APP_URL) IMAGE=$(IMAGE) TAG=$(TAG) \
		TRIVY_IMAGE=$(TRIVY_IMAGE) ./scripts/screenshots/capture.sh
	cd scripts/screenshots && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm ci --no-audit --no-fund --silent
	APP_URL=$(APP_URL) node scripts/screenshots/render.mjs

##@ Housekeeping
.PHONY: clean
clean: down ## Remove the cluster, local images, caches and generated files of this project
	-docker image rm $$(docker image ls --format '{{.Repository}}:{{.Tag}}' | grep '^$(IMAGE):') 2>/dev/null
	-docker volume rm $(PROJECT)-trivy-cache 2>/dev/null
	rm -rf $(VENV) .artifacts .cache .kube scripts/screenshots/node_modules \
		app/.pytest_cache app/.ruff_cache app/.coverage
	find terraform -type d -name .terraform -prune -exec rm -rf {} +
	find app -type d -name __pycache__ -prune -exec rm -rf {} +
