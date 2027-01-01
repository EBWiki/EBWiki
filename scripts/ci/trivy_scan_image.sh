#!/usr/bin/env bash
# Scan a local Docker image ref. Exits non-zero on secrets or fixable HIGH/CRITICAL vulns.
# Never prints matched secret values (Trivy redacts; we avoid dumping raw JSON to the log).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE_REF="${1:?image ref required}"
SARIF_OUT="${2:-${RUNNER_TEMP:-/tmp}/trivy-vuln.sarif}"

export PATH="${HOME}/.local/bin:${PATH}"

"${ROOT}/scripts/ci/install_trivy.sh"

GENERATED_IGNORE="$(mktemp)"
IGNORE_BASENAME="$(basename "${GENERATED_IGNORE}")"
trap 'rm -f "${GENERATED_IGNORE}"' EXIT
python3 - "${ROOT}/.trivyignore.yaml" "${GENERATED_IGNORE}" <<'PY'
import re
import sys
from pathlib import Path

src = Path(sys.argv[1])
dst = Path(sys.argv[2])
text = src.read_text()
blocks = re.split(r"\n\s*-\s*id:\s*", text)
lines: list[str] = ["# Generated from .trivyignore.yaml; do not edit."]
if len(blocks) > 1:
    for block in blocks[1:]:
        vuln_id, rest = block.split("\n", 1)
        vuln_id = vuln_id.strip()
        statement = ""
        expiry = ""
        for row in rest.splitlines():
            row = row.strip()
            if row.startswith("statement:"):
                statement = row.split(":", 1)[1].strip()
            elif row.startswith("expired_at:"):
                expiry = row.split(":", 1)[1].strip()[:10]
        comment_parts = [p for p in (f"exp:{expiry}" if expiry else "", statement) if p]
        if comment_parts:
            lines.append(f"# {'; '.join(comment_parts)}")
        lines.append(vuln_id)
dst.write_text("\n".join(lines) + "\n")
PY

echo "trivy_waiver_ids (count only): $(grep -cve '^\s*#' "${GENERATED_IGNORE}" || true)"

scan() {
  (cd "${ROOT}" && trivy image "$@")
}

echo "Scanning image (secrets)…"
scan \
  --config "${ROOT}/trivy.yaml" \
  --scanners secret \
  --severity HIGH,CRITICAL \
  --exit-code 1 \
  --quiet \
  "${IMAGE_REF}"
echo "Secret scan: no unexpected findings."

echo "Scanning image (vulnerabilities, SARIF for Code Scanning)…"
scan \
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
scan \
  --config trivy.yaml \
  --scanners vuln \
  --severity HIGH,CRITICAL \
  --ignore-unfixed \
  --ignorefile "${GENERATED_IGNORE}" \
  --skip-dirs usr/local/lib/ruby/gems/3.4.0/specifications \
  --exit-code 1 \
  --quiet \
  "${IMAGE_REF}"

report_json="$(mktemp)"
scan \
  --config trivy.yaml \
  --scanners vuln \
  --severity HIGH,CRITICAL,MEDIUM,LOW \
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