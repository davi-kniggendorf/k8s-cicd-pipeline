#!/usr/bin/env bash
# Trivy image scan, same policy as CI: fail on fixable CRITICAL/HIGH vulnerabilities.
# Also prints a one-glance summary of everything Trivy knows about the image.
#
#   scripts/scan.sh <image-ref>
set -Eeuo pipefail

IMAGE_REF="${1:?usage: scan.sh <image-ref>}"
TRIVY_IMAGE="${TRIVY_IMAGE:-aquasec/trivy:0.76.2}"
CACHE_VOLUME="${TRIVY_CACHE_VOLUME:-k8s-cicd-pipeline-trivy-cache}"

trivy() {
  docker run --rm \
    -v /var/run/docker.sock:/var/run/docker.sock \
    -v "${CACHE_VOLUME}:/root/.cache/trivy" \
    "${TRIVY_IMAGE}" "$@"
}

gate_rc=0
trivy image --quiet --scanners vuln --severity CRITICAL,HIGH --ignore-unfixed \
  --exit-code 1 --format table "${IMAGE_REF}" || gate_rc=$?

trivy image --quiet --scanners vuln --format json "${IMAGE_REF}" | jq -r '
  [.Results[]? | .Vulnerabilities // [] | .[]] as $v
  | ($v | map(select(.Status == "fixed"))) as $fixable
  | ($v | map(select(.Status != "fixed"))) as $unfixed
  | "Fixable CRITICAL/HIGH (gate): \($fixable | map(select(.Severity == "CRITICAL" or .Severity == "HIGH")) | length)",
    "Fixable, any severity:        \($fixable | length)",
    "Unfixed upstream (base OS):   \(["CRITICAL", "HIGH", "MEDIUM", "LOW", "UNKNOWN"] | map(. as $s | "\($s)=\($unfixed | map(select(.Severity == $s)) | length)") | join(" "))"'

if [[ "${gate_rc}" -ne 0 ]]; then
  echo "Trivy gate: FAILED (fixable CRITICAL/HIGH vulnerabilities found)"
  exit "${gate_rc}"
fi
echo "Trivy gate: PASSED"
