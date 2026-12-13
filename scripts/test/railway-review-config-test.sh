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

START_MSG="review config (top level) must set startCommand to 'bundle exec puma -C config/puma.rb'"

expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-uses-staging-dockerfile.toml" \
  "review config (top level) must build Dockerfile.review"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-sets-predeploy.toml" \
  "review config (top level) must not set preDeployCommand"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-no-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-boolean-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-blank-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-env-dockerfile-override.toml" \
  "review config (environment production) must build Dockerfile.review"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-env-predeploy-override.toml" \
  "review config (environment production) must not set preDeployCommand"
expect_rejected "$FIXTURES/staging-wrong-dockerfile.toml" "$ROOT/railway.review.toml" \
  "staging config must build Dockerfile.railway"
expect_rejected "$FIXTURES/staging-env-dockerfile-override.toml" "$ROOT/railway.review.toml" \
  "staging config (environment staging) must build Dockerfile.railway"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-railpack-builder.toml" \
  "review config (top level) must use builder DOCKERFILE"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-env-railpack-builder.toml" \
  "review config (environment production) must use builder DOCKERFILE"
expect_rejected "$FIXTURES/staging-railpack-builder.toml" "$ROOT/railway.review.toml" \
  "staging config (top level) must use builder DOCKERFILE"
expect_rejected "$FIXTURES/staging-env-railpack-builder.toml" "$ROOT/railway.review.toml" \
  "staging config (environment staging) must use builder DOCKERFILE"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-boolean-build.toml" \
  "review config (top level): [build] must be a table"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-boolean-environment.toml" \
  "review config: [environments.production] must be a table"
expect_rejected "$FIXTURES/staging-boolean-env-deploy.toml" "$ROOT/railway.review.toml" \
  "staging config (environment staging): [deploy] must be a table"

echo "All railway review config tests passed."
