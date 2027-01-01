#!/usr/bin/env bash
# Set GITHUB_OUTPUT keys latest, semver, main (true/false) for Docker Hub publish tags.
set -euo pipefail

latest=false
semver=false
main=false

tag=""
if [ -n "${RELEASE_TAG_NAME:-}" ]; then
  tag="${RELEASE_TAG_NAME}"
elif [[ "${GITHUB_REF:-}" == refs/tags/* ]]; then
  tag="${GITHUB_REF#refs/tags/}"
fi

is_stable_semver() {
  [[ "${1}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

is_semver_tag() {
  [[ "${1}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$ ]]
}

case "${GITHUB_EVENT_NAME}" in
  push)
    if [ "${GITHUB_REF}" = "refs/heads/main" ]; then
      main=true
    elif [[ "${GITHUB_REF}" == refs/tags/v* ]]; then
      is_semver_tag "${tag}" || {
        echo "Invalid semver tag for publish: ${tag}" >&2
        exit 1
      }
      semver=true
      if is_stable_semver "${tag}"; then
        latest=true
      fi
    fi
    ;;
  release)
    is_semver_tag "${tag}" || {
      echo "Invalid release tag for publish: ${tag}" >&2
      exit 1
    }
    semver=true
    if [ "${RELEASE_PRERELEASE:-false}" != "true" ] && is_stable_semver "${tag}"; then
      latest=true
    fi
    ;;
  workflow_dispatch)
    if [ "${GITHUB_REF}" = "refs/heads/main" ]; then
      main=true
    fi
    ;;
esac

{
  echo "latest=${latest}"
  echo "semver=${semver}"
  echo "main=${main}"
} >> "${GITHUB_OUTPUT}"