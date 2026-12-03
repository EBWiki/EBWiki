#!/usr/bin/env bash
# Installs a pinned gitleaks release into ./bin-gitleaks and checks it against
# the checksum file published with that release.
set -euo pipefail

version="${GITLEAKS_VERSION:?set GITLEAKS_VERSION, for example 8.21.2}"
dest="${1:-$PWD/bin-gitleaks}"
base="https://github.com/gitleaks/gitleaks/releases/download/v${version}"
archive="gitleaks_${version}_linux_x64.tar.gz"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

curl -fsSL -o "$work/$archive" "$base/$archive"
curl -fsSL -o "$work/checksums.txt" "$base/gitleaks_${version}_checksums.txt"
(cd "$work" && grep " ${archive}\$" checksums.txt | sha256sum -c -)

mkdir -p "$dest"
tar -xzf "$work/$archive" -C "$dest" gitleaks
"$dest/gitleaks" version
