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

export CASE_PORTRAIT_SAMPLE_URL=https://staging.example/uploads/case/avatar/1/sample.jpg
cat >"$stub_bin/curl" <<'CURL'
#!/usr/bin/env bash
if [[ "$*" == *"max-keys=1"* ]]; then
  echo 403
  exit 0
fi
echo 200
CURL
chmod +x "$stub_bin/curl"

if ! "$SCRIPT" | grep -q 'sample portrait HTTP 200'; then
  fail "expected sample portrait pass"
fi
pass "sample portrait check"

echo "All case portrait healthcheck tests passed."