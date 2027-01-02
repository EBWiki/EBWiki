#!/usr/bin/env bash
# Confirms case portrait storage is configured and a sample object URL returns HTTP 200.
# Reads only env vars already injected at deploy time (Doppler / Railway). No secrets in logs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/infra-curl.sh
source "$ROOT/scripts/lib/infra-curl.sh"

fail() {
  echo "case-portraits-healthcheck: FAIL: $*" >&2
  exit 1
}

pass() {
  echo "case-portraits-healthcheck: PASS: $*"
}

bucket="${STORAGE_BUCKET:-${S3_BUCKET:-}}"
endpoint="${STORAGE_ENDPOINT:-}"
sample_url="${CASE_PORTRAIT_SAMPLE_URL:-}"

if [ -z "$bucket" ]; then
  fail "STORAGE_BUCKET or S3_BUCKET is unset"
fi

if [ -n "$endpoint" ]; then
  if [ -z "${STORAGE_ACCESS_KEY_ID:-}" ] || [ -z "${STORAGE_SECRET_ACCESS_KEY:-}" ]; then
    fail "STORAGE_ENDPOINT is set but STORAGE_ACCESS_KEY_ID or STORAGE_SECRET_ACCESS_KEY is missing"
  fi
  # List one object (or bucket root) via S3 API — expect 200/403, not connection failure.
  list_url="${endpoint%/}/${bucket}?max-keys=1"
  code="$(infra_curl_head_code "$list_url")" || code="000"
  if [ "$code" = "000" ]; then
    fail "could not reach storage endpoint ${endpoint}"
  fi
  pass "storage endpoint reachable (HTTP ${code}) for bucket ${bucket}"
else
  pass "legacy AWS storage mode (no STORAGE_ENDPOINT); bucket name present"
fi

if [ -z "$sample_url" ]; then
  echo "case-portraits-healthcheck: SKIP sample portrait (CASE_PORTRAIT_SAMPLE_URL unset)"
  exit 0
fi

portrait_code="$(infra_curl_head_code "$sample_url")" || portrait_code="000"
if [ "$portrait_code" != "200" ]; then
  fail "sample portrait ${sample_url} returned HTTP ${portrait_code}, expected 200"
fi

pass "sample portrait HTTP 200"