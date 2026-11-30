#!/usr/bin/env bash
# Walks through the running deployment: resources, a few API calls and an HPA scale-out.
#
#   DEMO_LOAD=0          skip the load test
#   DEMO_LOAD_SECONDS    duration of the load test (default 90)
set -Eeuo pipefail

NAMESPACE="${NAMESPACE:-quotes}"
RELEASE="${RELEASE:-quotes-api}"
APP_URL="${APP_URL:-http://127.0.0.1:8090}"
DEMO_LOAD="${DEMO_LOAD:-1}"
DEMO_LOAD_SECONDS="${DEMO_LOAD_SECONDS:-90}"
ARTIFACTS_DIR="${ARTIFACTS_DIR:-.artifacts}"

cd "$(dirname "$0")/.."
# Always target the project's kind cluster, never the user's default kubeconfig.
export KUBECONFIG="${PWD}/.kube/config"

section() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
run() { printf '\033[2m$ %s\033[0m\n' "$*"; "$@"; }

mkdir -p "${ARTIFACTS_DIR}"

# Right after a rollout metrics-server has no samples yet; the HPA would show <unknown>.
wait_for_metrics() {
  local utilization ready sampled
  for _ in $(seq 1 36); do
    utilization="$(kubectl -n "${NAMESPACE}" get hpa "${RELEASE}" \
      -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}' 2>/dev/null || true)"
    ready="$(kubectl -n "${NAMESPACE}" get deploy "${RELEASE}" -o jsonpath='{.status.readyReplicas}' 2>/dev/null || true)"
    sampled="$(kubectl -n "${NAMESPACE}" top pods --no-headers 2>/dev/null | wc -l || true)"
    if [[ -n "${utilization}" && -n "${ready}" && "${sampled}" -ge "${ready}" ]]; then
      return 0
    fi
    sleep 5
  done
  echo "metrics still unavailable after 180s" >&2
  return 1
}

section "Waiting for pod metrics (metrics-server + HPA)"
wait_for_metrics && echo "metrics available"

section "Cluster nodes"
run kubectl get nodes

section "Workload resources"
run kubectl -n "${NAMESPACE}" get pods,svc,hpa,pdb -o wide

section "Helm release"
run helm list -n "${NAMESPACE}"

section "Pod resource usage (metrics-server)"
run kubectl -n "${NAMESPACE}" top pods

section "Calling the API at ${APP_URL}"
run curl -fsS "${APP_URL}/version"; echo
run curl -fsS "${APP_URL}/api/v1/quotes/random"; echo
run curl -fsS "${APP_URL}/api/v1/quotes?tag=reliability&limit=2"; echo
printf '\033[2m$ curl -s %s/metrics | grep ^http_requests_total\033[0m\n' "${APP_URL}"
curl -fsS "${APP_URL}/metrics" | grep '^http_requests_total' | head -5

if [[ "${DEMO_LOAD}" != "1" ]]; then
  section "Skipping load test (DEMO_LOAD=${DEMO_LOAD})"
  exit 0
fi

section "Autoscaling: ${DEMO_LOAD_SECONDS}s of CPU load against /api/v1/work"
python3 scripts/load-test.py --url "${APP_URL}" --duration "${DEMO_LOAD_SECONDS}" --concurrency 16 &
load_pid=$!

watch_file="${ARTIFACTS_DIR}/hpa-watch.txt"
row() { printf '%-10s %-12s %-8s %-10s %-8s %s\n' "$@"; }
{
  printf '# HPA %s/%s sampled every 15s while the load test runs\n' "${NAMESPACE}" "${RELEASE}"
  row TIME "CPU(avg)" TARGET REPLICAS DESIRED PODS-READY
} | tee "${watch_file}"

end=$((SECONDS + DEMO_LOAD_SECONDS + 15))
while ((SECONDS < end)); do
  IFS='|' read -r cpu target current desired < <(kubectl -n "${NAMESPACE}" get hpa "${RELEASE}" \
    -o jsonpath='{.status.currentMetrics[0].resource.current.averageUtilization}|{.spec.metrics[0].resource.target.averageUtilization}|{.status.currentReplicas}|{.status.desiredReplicas}{"\n"}')
  ready="$(kubectl -n "${NAMESPACE}" get deploy "${RELEASE}" -o jsonpath='{.status.readyReplicas}')"
  row "$(date +%H:%M:%S)" "${cpu:-?}%" "${target}%" "${current}" "${desired}" "${ready}" | tee -a "${watch_file}"
  sleep 15
done
wait "${load_pid}"

section "After the load test"
{
  printf '$ kubectl -n %s get hpa\n' "${NAMESPACE}"
  kubectl -n "${NAMESPACE}" get hpa
  printf '\n$ kubectl -n %s get pods -o wide\n' "${NAMESPACE}"
  kubectl -n "${NAMESPACE}" get pods -o wide
  printf '\n$ kubectl -n %s top pods\n' "${NAMESPACE}"
  kubectl -n "${NAMESPACE}" top pods
} | tee "${ARTIFACTS_DIR}/hpa-after.txt"
echo
echo "HPA scales back down after the 60s stabilisation window (see values.yaml)."
