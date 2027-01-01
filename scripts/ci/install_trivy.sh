#!/usr/bin/env bash
# Install a pinned Trivy release with checksum verification.
set -euo pipefail

TRIVY_VERSION="${TRIVY_VERSION:-0.77.0}"
TRIVY_CHECKSUM_linux_amd64="${TRIVY_CHECKSUM_linux_amd64:-c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6}"

install_dir="${HOME}/.local/bin"
mkdir -p "${install_dir}"

if command -v trivy >/dev/null 2>&1 && trivy --version 2>/dev/null | grep -q "Version: ${TRIVY_VERSION}"; then
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

archive="trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz"
url="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/${archive}"

curl -fsSL "${url}" -o "${tmp}/${archive}"
(
  cd "${tmp}"
  echo "${TRIVY_CHECKSUM_linux_amd64}  ${archive}" | sha256sum -c -
)

tar -xzf "${tmp}/${archive}" -C "${tmp}" trivy
install -m 0755 "${tmp}/trivy" "${install_dir}/trivy"
if [ -n "${GITHUB_PATH:-}" ]; then
  echo "${install_dir}" >> "${GITHUB_PATH}"
fi
export PATH="${install_dir}:${PATH}"

trivy --version