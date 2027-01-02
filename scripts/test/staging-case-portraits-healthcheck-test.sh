#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$ROOT/scripts/staging-case-portraits-healthcheck.sh"
STAGING_HOST="${STAGING_APP_HOST:-staging.ebwiki.org}"
GOOD_SAMPLE="https://${STAGING_HOST}/uploads/case/avatar/1/sample.jpg"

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
unset STAGING_USERNAME
unset STAGING_PASSWORD

stub_bin="$(mktemp -d)"
trap 'rm -rf "$stub_bin"' EXIT

write_curl_stub() {
  cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
if [[ "$*" == *"max-keys=1"* ]]; then
  echo 403
  exit 0
fi
if [[ "$*" == *"-u"* ]]; then
  echo "curl must not use -u on argv" >&2
  exit 99
fi
if [[ "$*" == *"-K"* ]]; then
  config="$(cat)"
  if grep -q '^user = ' <<<"$config"; then
    echo 200
    exit 0
  fi
fi
echo 401
CURL
  chmod +x "$stub_bin/curl"
}

write_curl_stub
export PATH="$stub_bin:$PATH"

if ! output="$("$SCRIPT" 2>&1)"; then
  fail "healthcheck script exited nonzero: $output"
fi
if ! grep -q 'endpoint reachable' <<<"$output"; then
  fail "expected endpoint reachable message, got: $output"
fi
pass "healthcheck passes with stubbed endpoint"

write_curl_stub
cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
exit 7
CURL
chmod +x "$stub_bin/curl"

if "$SCRIPT" 2>/dev/null; then
  fail "expected healthcheck to fail when endpoint is unreachable"
fi
pass "healthcheck fails on unreachable endpoint"

write_curl_stub
export CASE_PORTRAIT_SAMPLE_URL="$GOOD_SAMPLE"
if "$SCRIPT" 2>/dev/null; then
  fail "expected sample check to fail with 401 and no basic auth"
fi
pass "sample portrait fails with 401 without staging login"

export STAGING_USERNAME=ci
export STAGING_PASSWORD=secret
write_curl_stub
if ! "$SCRIPT" | grep -q 'sample portrait HTTP 200'; then
  fail "expected sample portrait pass with staging basic auth"
fi
pass "sample portrait passes with staging basic auth on ${STAGING_HOST}"

write_curl_stub
export CASE_PORTRAIT_SAMPLE_URL="https://evil.example/uploads/case/avatar/1/sample.jpg"
unset STAGING_USERNAME
unset STAGING_PASSWORD
if "$SCRIPT" 2>&1 | grep -q 'sample portrait HTTP 200'; then
  fail "foreign host must not succeed"
fi
if "$SCRIPT" 2>/dev/null; then
  fail "foreign host sample URL must be rejected"
fi
pass "rejects foreign host sample URL"

export STAGING_USERNAME=ci
export STAGING_PASSWORD=secret
if "$SCRIPT" 2>/dev/null; then
  fail "must not send staging login to a foreign host"
fi
pass "does not send staging login to foreign host"

write_curl_stub
unset STAGING_USERNAME
unset STAGING_PASSWORD
export CASE_PORTRAIT_SAMPLE_URL="https://${STAGING_HOST}/uploads/${STAGING_HOST}/sample.jpg"
if "$SCRIPT" 2>/dev/null; then
  fail "staging host in path must be rejected"
fi
pass "rejects staging host embedded in path"

export CASE_PORTRAIT_SAMPLE_URL="https://user:pass@${STAGING_HOST}/uploads/sample.jpg"
if "$SCRIPT" 2>/dev/null; then
  fail "userinfo in URL must be rejected"
fi
pass "rejects userinfo in sample URL"

export CASE_PORTRAIT_SAMPLE_URL="http://${STAGING_HOST}/uploads/sample.jpg"
if "$SCRIPT" 2>/dev/null; then
  fail "http sample URL must be rejected"
fi
pass "rejects http sample URL"

export CASE_PORTRAIT_SAMPLE_URL="https://pub-12345.r2.dev/portrait.jpg"
if "$SCRIPT" 2>/dev/null; then
  fail "r2.dev sample URL must be rejected"
fi
pass "rejects r2.dev sample URL"

export CASE_PORTRAIT_SAMPLE_URL="https://acct.r2.cloudflarestorage.com/bucket/key.jpg"
if "$SCRIPT" 2>/dev/null; then
  fail "direct R2 storage URL must be rejected"
fi
pass "rejects direct R2 storage sample URL"

echo "All case portrait healthcheck tests passed."