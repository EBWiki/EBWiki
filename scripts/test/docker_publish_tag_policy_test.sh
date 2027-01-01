#!/usr/bin/env bash
# Assert publish_docker_image.yml keeps :latest off main merges and on releases.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/publish_docker_image.yml"

grep -q 'value=latest,enable=\${{ github.event_name == '\''release'\'' || startsWith(github.ref, '\''refs/tags/v'\'') }}' \
  "${WORKFLOW}" || {
  echo "release-only :latest enable expression missing in ${WORKFLOW}" >&2
  exit 1
}

grep -q 'prefix=sha-,format=short' "${WORKFLOW}" || {
  echo "sha- tag for main merges missing in ${WORKFLOW}" >&2
  exit 1
}

if grep -qE '^\s+ebwiki/ebwiki:latest' "${WORKFLOW}"; then
  echo "hard-coded ebwiki/ebwiki:latest tag line must not appear (use metadata-action)" >&2
  exit 1
fi

echo "docker publish tag policy checks passed"