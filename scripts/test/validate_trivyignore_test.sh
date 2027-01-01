#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VALIDATOR="${ROOT}/scripts/ci/validate_trivyignore.sh"

"${VALIDATOR}"

tmpdir="$(mktemp -d)"
trap 'rm -rf "${tmpdir}"' EXIT

cat > "${tmpdir}/expired.yaml" <<'YAML'
vulnerabilities:
  - id: CVE-2099-0001
    statement: expired waiver
    expired_at: 2020-01-01T00:00:00Z
YAML

if "${VALIDATOR}" "${tmpdir}/expired.yaml"; then
  echo "expected expired waiver to fail validation" >&2
  exit 1
fi

if grep -q '\.trivyignore\.ci' "${ROOT}/scripts/ci/trivy_scan_image.sh"; then
  echo "trivy_scan_image.sh must not reference .trivyignore.ci" >&2
  exit 1
fi

echo "validate_trivyignore tests passed"