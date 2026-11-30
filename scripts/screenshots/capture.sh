#!/usr/bin/env bash
# Captures REAL command output into .artifacts/screenshots/*.txt; render.mjs turns each file
# into a terminal-style PNG. Requires the kind cluster to be up (make up) and, for the
# autoscaling capture, a previous `make demo` run (it records .artifacts/hpa-watch.txt).
set -Eeuo pipefail

cd "$(dirname "$0")/../.."
# Always target the project's kind cluster, never the user's default kubeconfig.
export KUBECONFIG="${PWD}/.kube/config"

NAMESPACE="${NAMESPACE:-quotes}"
RELEASE="${RELEASE:-quotes-api}"
IMAGE="${IMAGE:-ghcr.io/davi-kniggendorf/k8s-cicd-pipeline}"
TAG="${TAG:-dev}"
OUT=".artifacts/screenshots"
mkdir -p "${OUT}"

strip_ansi() { sed -E 's/\x1b\[[0-9;]*[A-Za-z]//g'; }

# cap FILE "displayed command" command [args...]
cap() {
  local file="${OUT}/$1" shown="$2"
  shift 2
  printf '$ %s\n' "${shown}" >>"${file}"
  "$@" 2>&1 | strip_ansi >>"${file}" || true
  printf '\n' >>"${file}"
}

reset() { : >"${OUT}/$1"; }

echo "Capturing cluster state"
reset kubectl-resources.txt
cap kubectl-resources.txt "kubectl get nodes" kubectl get nodes
cap kubectl-resources.txt "kubectl -n ${NAMESPACE} get pods,svc,hpa,pdb" \
  kubectl -n "${NAMESPACE}" get pods,svc,hpa,pdb
cap kubectl-resources.txt "kubectl -n ${NAMESPACE} get pods -o wide   # one replica per worker node" \
  kubectl -n "${NAMESPACE}" get pods -o wide
cap kubectl-resources.txt "helm list -n ${NAMESPACE}" helm list -n "${NAMESPACE}"

echo "Capturing helm test + smoke test"
reset helm-test-smoke.txt
cap helm-test-smoke.txt "helm test ${RELEASE} -n ${NAMESPACE} --logs" \
  bash -c "helm test '${RELEASE}' -n '${NAMESPACE}' --logs | sed -n '/^TEST SUITE/,/^NOTES/p;/^POD LOGS/,\$p' | grep -v '^NOTES'"
kubectl -n "${NAMESPACE}" delete pod -l app.kubernetes.io/component=test --ignore-not-found >/dev/null
cap helm-test-smoke.txt "make smoke-test" make -s smoke-test

echo "Capturing autoscaling run"
if [[ -s .artifacts/hpa-watch.txt ]]; then
  reset hpa-autoscaling.txt
  {
    printf '$ make demo   # 90s load test: 16 concurrent workers -> /api/v1/work\n'
    strip_ansi <.artifacts/hpa-watch.txt
    printf '\n'
  } >>"${OUT}/hpa-autoscaling.txt"
  if [[ -s .artifacts/hpa-after.txt ]]; then
    {
      printf '# state right after the load test, recorded by make demo\n'
      strip_ansi <.artifacts/hpa-after.txt
    } >>"${OUT}/hpa-autoscaling.txt"
  fi
else
  echo "  skipped: run 'make demo' first to record .artifacts/hpa-watch.txt"
fi

echo "Capturing image security"
reset image-security.txt
cap image-security.txt "docker images ${IMAGE}:${TAG}" \
  docker images "${IMAGE}:${TAG}" --format 'table {{.Repository}}\t{{.Tag}}\t{{.ID}}\t{{.Size}}'
cap image-security.txt "docker image inspect ${IMAGE}:${TAG} --format 'User={{.Config.User}} Entrypoint={{.Config.Entrypoint}}'" \
  docker image inspect "${IMAGE}:${TAG}" --format 'User={{.Config.User}} Entrypoint={{.Config.Entrypoint}}'
cap image-security.txt "docker run --rm --entrypoint /bin/sh ${IMAGE}:${TAG}   # distroless: no shell" \
  docker run --rm --entrypoint /bin/sh "${IMAGE}:${TAG}"
cap image-security.txt "make scan   # trivy ${TRIVY_IMAGE:-}" make -s scan TAG="${TAG}"

echo "Capturing quality gates"
reset quality-gates.txt
cap quality-gates.txt "make lint-python   # ruff check + ruff format --check" make -s lint-python
cap quality-gates.txt "make test   # pytest + coverage" make -s test PYTEST_ARGS=-q
cap quality-gates.txt "make lint-docker   # hadolint" make -s lint-docker
cap quality-gates.txt "make lint-actions   # actionlint + shellcheck" make -s lint-actions

echo "Capturing IaC validation"
reset iac-validation.txt
cap iac-validation.txt "make helm-validate   # helm lint --strict + kubeconform -strict" make -s helm-validate
cap iac-validation.txt "make tf-validate   # terraform fmt -check, init -backend=false, validate" make -s tf-validate

echo "Captured files:"
ls -1 "${OUT}"
