#!/usr/bin/env bash
# Post-deploy smoke test. Used by `make smoke-test`, `make demo` and the CI deploy job.
#
#   BASE_URL         target (default http://127.0.0.1:8090)
#   EXPECTED_COMMIT  if set, /version must report this commit
#   EXPECTED_ENV     if set, /version must report this environment
set -Eeuo pipefail

BASE_URL="${BASE_URL:-http://127.0.0.1:8090}"
EXPECTED_COMMIT="${EXPECTED_COMMIT:-}"
EXPECTED_ENV="${EXPECTED_ENV:-}"

failures=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }

# Wait until the service answers (NodePort / rollout can take a few seconds).
for attempt in $(seq 1 30); do
  if curl -fsS -o /dev/null --max-time 2 "${BASE_URL}/healthz"; then
    break
  fi
  if [[ "${attempt}" -eq 30 ]]; then
    echo "Service at ${BASE_URL} did not become reachable" >&2
    exit 1
  fi
  sleep 2
done

echo "Smoke testing ${BASE_URL}"

expect_status() {
  local path="$1" want="$2" got
  got="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "${BASE_URL}${path}")"
  if [[ "${got}" == "${want}" ]]; then pass "GET ${path} -> ${got}"; else fail "GET ${path} -> ${got} (want ${want})"; fi
}

expect_status /healthz 200
expect_status /readyz 200
expect_status /docs 200
expect_status /api/v1/quotes 200
expect_status /api/v1/quotes/1 200
expect_status /api/v1/quotes/9999 404

quote="$(curl -fsS --max-time 5 "${BASE_URL}/api/v1/quotes/random")"
if jq -e '(.id | type == "number") and (.text | length > 0)' >/dev/null <<<"${quote}"; then
  pass "random quote: $(jq -r '"\(.text) - \(.author)"' <<<"${quote}")"
else
  fail "random quote payload invalid: ${quote}"
fi

version="$(curl -fsS --max-time 5 "${BASE_URL}/version")"
pass "version: $(jq -c . <<<"${version}")"
if [[ -n "${EXPECTED_COMMIT}" ]]; then
  if [[ "$(jq -r .commit <<<"${version}")" == "${EXPECTED_COMMIT}" ]]; then
    pass "running commit matches ${EXPECTED_COMMIT}"
  else
    fail "running commit $(jq -r .commit <<<"${version}") != ${EXPECTED_COMMIT}"
  fi
fi
if [[ -n "${EXPECTED_ENV}" ]]; then
  if [[ "$(jq -r .environment <<<"${version}")" == "${EXPECTED_ENV}" ]]; then
    pass "environment is ${EXPECTED_ENV}"
  else
    fail "environment $(jq -r .environment <<<"${version}") != ${EXPECTED_ENV}"
  fi
fi

if curl -fsS --max-time 5 "${BASE_URL}/metrics" | grep -q '^app_build_info{'; then
  pass "Prometheus metrics exposed (app_build_info)"
else
  fail "app_build_info metric missing"
fi

if [[ "${failures}" -gt 0 ]]; then
  echo "Smoke test FAILED (${failures} check(s))"
  exit 1
fi
echo "Smoke test PASSED"
