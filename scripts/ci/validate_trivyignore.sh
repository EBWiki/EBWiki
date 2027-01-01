#!/usr/bin/env bash
# Fail when .trivyignore.yaml waivers are incomplete or past expired_at.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IGNORE_YAML="${1:-${ROOT}/.trivyignore.yaml}"

python3 - "${IGNORE_YAML}" <<'PY'
import sys
from datetime import datetime, timezone
from pathlib import Path

try:
    import yaml
except ImportError:
    sys.stderr.write("PyYAML is required to validate .trivyignore.yaml\n")
    sys.exit(1)

path = Path(sys.argv[1])
if not path.is_file():
    print("validate_trivyignore: no waiver file (ok)")
    sys.exit(0)

data = yaml.safe_load(path.read_text()) or {}
vulns = data.get("vulnerabilities") or []
if not vulns:
    print("validate_trivyignore: no waivers declared (ok)")
    sys.exit(0)

now = datetime.now(timezone.utc)
errors = []

for idx, entry in enumerate(vulns, start=1):
    if not isinstance(entry, dict):
        errors.append(f"entry {idx}: must be a mapping")
        continue
    vuln_id = (entry.get("id") or "").strip()
    statement = (entry.get("statement") or "").strip()
    expired_raw = entry.get("expired_at")

    if not vuln_id:
        errors.append(f"entry {idx}: missing id")
    if not statement:
        errors.append(f"entry {idx} ({vuln_id or 'no-id'}): missing statement")
    if not expired_raw:
        errors.append(f"entry {idx} ({vuln_id or 'no-id'}): missing expired_at")
        continue

    try:
        expired_at = datetime.fromisoformat(str(expired_raw).replace("Z", "+00:00"))
        if expired_at.tzinfo is None:
            expired_at = expired_at.replace(tzinfo=timezone.utc)
    except ValueError:
        errors.append(f"entry {idx} ({vuln_id}): invalid expired_at {expired_raw!r}")
        continue

    if expired_at <= now:
        errors.append(
            f"entry {idx} ({vuln_id}): waiver expired at {expired_at.isoformat()} (remove or fix upstream)"
        )

if errors:
    for line in errors:
        print(f"validate_trivyignore: {line}", file=sys.stderr)
    sys.exit(1)

print(f"validate_trivyignore: {len(vulns)} waiver(s) OK (not expired, all have reasons)")
PY
