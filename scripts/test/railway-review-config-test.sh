#!/usr/bin/env bash
# Staging reads railway.toml; the review services read railway.review.toml.
# This test fails if either file would let one take over the other (GKT-1057).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/scripts/lib/railway_config_check.py"
FIXTURES="$ROOT/scripts/test/fixtures/railway-review"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "PASS: $*"
}

python3 "$CHECK" "$ROOT/railway.toml" "$ROOT/railway.review.toml" \
  || fail "repo railway.toml and railway.review.toml should pass"
pass "repo configs keep staging and review services separate"

expect_rejected() {
  local staging="$1" review="$2" message="$3" output
  if output="$(python3 "$CHECK" "$staging" "$review")"; then
    fail "should reject: $message"
  fi
  grep -qF "$message" <<<"$output" || fail "expected '$message', got: $output"
  pass "rejects: $message"
}

expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-uses-staging-dockerfile.toml" \
  "review config must build Dockerfile.review"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-sets-predeploy.toml" \
  "review config must not set preDeployCommand"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-no-start.toml" \
  "review config must set startCommand"
expect_rejected "$FIXTURES/staging-wrong-dockerfile.toml" "$ROOT/railway.review.toml" \
  "staging config must build Dockerfile.railway"

echo "All railway review config tests passed."
