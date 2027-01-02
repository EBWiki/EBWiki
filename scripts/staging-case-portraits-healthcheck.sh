#!/usr/bin/env bash
# Confirms case portrait storage is configured and optional app-hosted sample URL returns HTTP 200.
# Reads only env vars already injected at deploy time (Doppler / Railway). No secrets in logs.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/infra-curl.sh
source "$ROOT/scripts/lib/infra-curl.sh"
# shellcheck source=lib/infra-sample-portrait-url.sh
source "$ROOT/scripts/lib/infra-sample-portrait-url.sh"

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
access_key="${STORAGE_ACCESS_KEY_ID:-${AWS_ACCESS_KEY_ID:-}}"
secret_key="${STORAGE_SECRET_ACCESS_KEY:-${AWS_SECRET_KEY_ID:-}}"

if [ -z "$bucket" ]; then
  fail "STORAGE_BUCKET or S3_BUCKET is unset"
fi

if [ -n "$endpoint" ]; then
  if [ -z "$access_key" ] || [ -z "$secret_key" ]; then
    fail "STORAGE_ENDPOINT is set but storage access key id or secret is missing"
  fi
  list_url="${endpoint%/}/${bucket}?max-keys=1"
  if ! code="$(infra_curl_head_code "$list_url")"; then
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

if ! sample_err="$(infra_refuse_unsafe_sample_portrait_url "$sample_url" 2>&1)"; then
  fail "$sample_err"
fi

sample_path="${sample_url%%\?*}"
basic_auth=""
if ! basic_auth="$(infra_staging_basic_auth_for_sample "$sample_url" 2>&1)"; then
  fail "$basic_auth"
fi

if ! portrait_code="$(infra_curl_head_code "$sample_url" "$basic_auth")"; then
  fail "sample portrait ${sample_path} is unreachable"
fi
if [ "$portrait_code" != "200" ]; then
  fail "sample portrait ${sample_path} returned HTTP ${portrait_code}, expected 200"
fi

pass "sample portrait HTTP 200"