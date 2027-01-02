#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/staging-case-portraits-healthcheck.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "PASS: $*"
}

export STORAGE_BUCKET=ebwiki-staging-case-uploads
export STORAGE_ENDPOINT=https://example.r2.cloudflarestorage.com
export STORAGE_ACCESS_KEY_ID=fake
export STORAGE_SECRET_ACCESS_KEY=fake
unset CASE_PORTRAIT_SAMPLE_URL

# Stub curl for infra_curl_head_code
stub_bin="$(mktemp -d)"
trap 'rm -rf "$stub_bin"' EXIT
cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
if [[ "$*" == *"max-keys=1"* ]]; then
  echo 403
  exit 0
fi
echo 000
exit 22
CURL
chmod +x "$stub_bin/curl"
export PATH="$stub_bin:$PATH"

if ! output="$("$SCRIPT" 2>&1)"; then
  fail "healthcheck script exited nonzero: $output"
fi
if ! grep -q 'endpoint reachable' <<<"$output"; then
  fail "expected endpoint reachable message, got: $output"
fi
pass "healthcheck passes with stubbed endpoint"

cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
exit 7
CURL
chmod +x "$stub_bin/curl"

if "$SCRIPT" 2>/dev/null; then
  fail "expected healthcheck to fail when endpoint is unreachable"
fi
pass "healthcheck fails on unreachable endpoint"

export CASE_PORTRAIT_SAMPLE_URL=https://staging.example/uploads/case/avatar/1/sample.jpg
cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
if [[ "$*" == *"max-keys=1"* ]]; then
  echo 403
  exit 0
fi
if [[ "$*" == *"-u"* ]]; then
  echo 200
  exit 0
fi
echo 401
CURL
chmod +x "$stub_bin/curl"

if "$SCRIPT" 2>/dev/null; then
  fail "expected sample check to fail with 401 and no basic auth"
fi
pass "sample portrait fails with 401 without staging login"

export STAGING_USERNAME=ci
export STAGING_PASSWORD=secret
if ! "$SCRIPT" | grep -q 'sample portrait HTTP 200'; then
  fail "expected sample portrait pass with basic auth"
fi
pass "sample portrait passes with staging basic auth"

export CASE_PORTRAIT_SAMPLE_URL=https://acct.r2.cloudflarestorage.com/bucket/key.jpg
if "$SCRIPT" 2>/dev/null; then
  fail "expected reject of direct R2 sample URL"
fi
pass "rejects direct R2 sample URL"

echo "All case portrait healthcheck tests passed."