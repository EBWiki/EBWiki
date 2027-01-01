#!/usr/bin/env bash
# Assert publish_docker_image.yml enforces Hub tag policy in the publish job.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/publish_docker_image.yml"

python3 - "${WORKFLOW}" <<'PY'
import re
import sys
from pathlib import Path

workflow = Path(sys.argv[1]).read_text()

if "cancel-in-progress: false" not in workflow:
    sys.exit("publish workflow must not cancel in-progress main merge publishes")

if re.search(r"^\s+ebwiki/ebwiki:latest\s*$", workflow, re.MULTILINE):
    sys.exit("hard-coded ebwiki/ebwiki:latest tag line must not appear")

block_match = re.search(
    r"- name: Docker meta\n\s+id: meta\n.*?tags: \|\n((?:\s+.+\n)+)",
    workflow,
    re.DOTALL,
)
if not block_match:
    sys.exit("could not find publish job Docker meta tags block")

tags_block = block_match.group(1)

def line_for(prefix: str) -> str:
    for line in tags_block.splitlines():
        stripped = line.strip()
        if stripped.startswith(prefix):
            return stripped
    sys.exit(f"missing metadata tags line starting with {prefix!r}")

latest_line = line_for("type=raw,value=latest,enable=")
semver_line = line_for("type=semver,pattern={{version}},enable=")
sha_line = line_for("type=sha,prefix=sha-,format=short,enable=")
run_line = line_for("type=raw,value=${{ github.run_number }},enable=")

for label, line in (
    ("latest", latest_line),
    ("semver", semver_line),
):
    if "workflow_dispatch" in line:
        sys.exit(f"{label} tag enable must not include workflow_dispatch")
    if "github.event_name == 'release'" not in line:
        sys.exit(f"{label} tag enable must include release events")

for label, line in (("sha", sha_line), ("run_number", run_line)):
    if "github.ref == 'refs/heads/main'" not in line:
        sys.exit(f"{label} tag enable must require refs/heads/main for dispatch and push")

if "{{git_url}}" in workflow or "{{sha}}" in workflow:
    sys.exit("workflow must not use unexpanded metadata-action label templates")

if "Validate semver release tag" not in workflow:
    sys.exit("missing semver validation step before publish")
PY

echo "docker publish tag policy checks passed"