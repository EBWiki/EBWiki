#!/usr/bin/env bash
# Scan a local Docker image ref. Exits non-zero on secrets or fixable HIGH/CRITICAL vulns.
# Never prints matched secret values (Trivy redacts; we avoid dumping raw JSON to the log).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE_REF="${1:?image ref required}"
SARIF_OUT="${2:-${RUNNER_TEMP:-/tmp}/trivy-vuln.sarif}"

export PATH="${HOME}/.local/bin:${PATH}"

"${ROOT}/scripts/ci/install_trivy.sh"

IGNORE_IDS="$(
  python3 - "${ROOT}/.trivyignore.yaml" <<'PY'
import sys
from pathlib import Path

try:
    import yaml  # type: ignore
except ImportError:
    yaml = None

path = Path(sys.argv[1])
text = path.read_text()
ids: list[str] = []
if yaml is not None:
    data = yaml.safe_load(text) or {}
    for row in data.get("vulnerabilities") or []:
        if row.get("id"):
            ids.append(str(row["id"]))
else:
    import re

    ids = re.findall(r"^\s*-\s*id:\s*(\S+)\s*$", text, re.MULTILINE)

print(",".join(ids))
PY
)"

ignore_args=()
if [ -n "${IGNORE_IDS}" ]; then
  ignore_args=(--ignore-ids "${IGNORE_IDS}")
fi

echo "Scanning image (secrets)…"
trivy image \
  --config "${ROOT}/trivy.yaml" \
  --scanners secret \
  --severity HIGH,CRITICAL \
  --exit-code 1 \
  --quiet \
  "${IMAGE_REF}"
echo "Secret scan: no unexpected findings."

echo "Scanning image (vulnerabilities, SARIF for Code Scanning)…"
trivy image \
  --config "${ROOT}/trivy.yaml" \
  --scanners vuln \
  --severity HIGH,CRITICAL \
  --ignore-unfixed \
  --format sarif \
  --output "${SARIF_OUT}" \
  --exit-code 0 \
  --quiet \
  "${IMAGE_REF}"

echo "Scanning image (vulnerabilities, gate on fixable HIGH/CRITICAL)…"
trivy image \
  --config "${ROOT}/trivy.yaml" \
  --scanners vuln \
  --severity HIGH,CRITICAL \
  --ignore-unfixed \
  "${ignore_args[@]}" \
  --ignorefile "${ROOT}/.trivyignore.yaml" \
  --exit-code 1 \
  --quiet \
  "${IMAGE_REF}"

report_json="$(mktemp)"
trivy image \
  --config "${ROOT}/trivy.yaml" \
  --scanners vuln \
  --severity HIGH,CRITICAL,MEDIUM,LOW \
  --ignorefile "${ROOT}/.trivyignore.yaml" \
  --format json \
  --output "${report_json}" \
  --exit-code 0 \
  --quiet \
  "${IMAGE_REF}"

python3 - "${report_json}" <<'PY'
import json
import sys
from collections import Counter

path = sys.argv[1]
with open(path, encoding="utf-8") as f:
    data = json.load(f)

sev = Counter()
unfixed = 0
fixable_hi = 0
for result in data.get("Results") or []:
    for vuln in result.get("Vulnerabilities") or []:
        s = vuln.get("Severity") or "UNKNOWN"
        sev[s] += 1
        if vuln.get("Status") == "fixed" or vuln.get("FixedVersion"):
            if s in ("CRITICAL", "HIGH"):
                fixable_hi += 1
        else:
            if s in ("CRITICAL", "HIGH"):
                unfixed += 1

print("trivy_vuln_summary (counts only):")
print(f"  by_severity: {dict(sev)}")
print(f"  high_or_critical_without_fix_version: {unfixed}")
print(f"  high_or_critical_with_fix_version: {fixable_hi}")
PY

rm -f "${report_json}"
echo "trivy_scan_image: OK"