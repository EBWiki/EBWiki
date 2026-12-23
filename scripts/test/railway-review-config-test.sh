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
  "review config (top level) must run release-tasks.sh --railway-review before deploy"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-no-start.toml" \
  "review config (top level) must run release-tasks.sh --railway-review before deploy"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-no-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-boolean-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-blank-start.toml" "$START_MSG"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-env-dockerfile-override.toml" \
  "review config (environment production) must build Dockerfile.review"
expect_rejected "$ROOT/railway.toml" "$FIXTURES/review-env-predeploy-override.toml" \
  "review config (environment production) must run release-tasks.sh --railway-review before deploy"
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

expect_rejected "$FIXTURES/staging-review-predeploy.toml" "$ROOT/railway.review.toml" \
  "staging config (top level) must run bash release-tasks.sh before deploy"
expect_rejected "$FIXTURES/staging-env-review-predeploy.toml" "$ROOT/railway.review.toml" \
  "staging config (environment staging) must run bash release-tasks.sh before deploy"

STUB_DIR="$(mktemp -d)"
trap 'rm -rf -- "$STUB_DIR"' EXIT
sed '/^preDeployCommand =/d' "$ROOT/railway.toml" > "$STUB_DIR/staging-no-hook.toml"
expect_rejected "$STUB_DIR/staging-no-hook.toml" "$ROOT/railway.review.toml" \
  "staging config (top level) must run bash release-tasks.sh before deploy"
cp "$ROOT/railway.toml" "$STUB_DIR/staging-override.toml"
printf '\n[environments.staging.deploy]\npreDeployCommand = ["echo skipped"]\n' >> "$STUB_DIR/staging-override.toml"
expect_rejected "$STUB_DIR/staging-override.toml" "$ROOT/railway.review.toml" \
  "staging config (environment staging) must run bash release-tasks.sh before deploy"
sed '/^\[deploy\]/a healthcheckPath = "/up"' "$ROOT/railway.review.toml" > "$STUB_DIR/shared-health.toml"
expect_rejected "$ROOT/railway.toml" "$STUB_DIR/shared-health.toml" \
  "review config (top level) must inherit service health checks"
cp "$ROOT/railway.review.toml" "$STUB_DIR/override-health.toml"
printf '\n[environments.review.deploy]\nhealthcheckTimeout = 90\n' >> "$STUB_DIR/override-health.toml"
expect_rejected "$ROOT/railway.toml" "$STUB_DIR/override-health.toml" \
  "review config (environment review) must inherit service health checks"
cat > "$STUB_DIR/bundle" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$RELEASE_TEST_LOG"
EOF
chmod +x "$STUB_DIR/bundle"

expect_release() {
  local label="$1" expected_status="$2" expected_calls="$3" mode="$4" status=0
  local args=()
  shift 4
  if [[ "$mode" == 'review' ]]; then
    args+=(--railway-review)
  fi
  : > "$STUB_DIR/calls"
  env -u EBWIKI_RUN_RELEASE_MIGRATIONS -u EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG \
    -u RAILWAY_PROJECT_NAME -u RAILWAY_SERVICE_NAME \
    PATH="$STUB_DIR:$PATH" RELEASE_TEST_LOG="$STUB_DIR/calls" "$@" \
    bash "$ROOT/release-tasks.sh" "${args[@]}" > "$STUB_DIR/output" 2>&1 || status=$?
  [[ "$status" == "$expected_status" && "$(cat "$STUB_DIR/calls")" == "$expected_calls" ]] \
    || fail "$label (exit $status): $(cat "$STUB_DIR/output")"
  pass "$label"
}

expect_release 'existing release still migrates by default' 0 'exec rails db:migrate' standard
expect_release 'standard release still migrates with the waiver set' 0 'exec rails db:migrate' standard \
  EBWIKI_RUN_RELEASE_MIGRATIONS=false
expect_release 'ordinary command rejects review maps with no review flags' 1 '' standard \
  RAILWAY_PROJECT_NAME=ebwiki-friendly-photos-review RAILWAY_SERVICE_NAME=ebwiki-maps
expect_release 'ordinary command rejects review maps with review flags set' 1 '' standard \
  RAILWAY_PROJECT_NAME=ebwiki-friendly-photos-review RAILWAY_SERVICE_NAME=ebwiki-maps \
  EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=true EBWIKI_RUN_RELEASE_MIGRATIONS=false
expect_release 'ordinary command retains review web migrations during fallback capture' 0 'exec rails db:migrate' standard \
  RAILWAY_PROJECT_NAME=ebwiki-friendly-photos-review RAILWAY_SERVICE_NAME=ebwiki-web

REVIEW_PROJECT=RAILWAY_PROJECT_NAME=ebwiki-friendly-photos-review
REVIEW_OPT_IN=EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=true
expect_release 'review configuration defaults off' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-web
expect_release 'review configuration set to false stops the deploy' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-maps EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=false
expect_release 'review configuration rejects a flag typo' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-web EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=yes
expect_release 'review configuration stays off outside the review project' 1 '' review \
  RAILWAY_PROJECT_NAME=ebwiki RAILWAY_SERVICE_NAME=ebwiki-web "$REVIEW_OPT_IN"
expect_release 'review configuration stays off on other services' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki "$REVIEW_OPT_IN"
expect_release 'opted-in review web runs migrations' 0 'exec rails db:migrate' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-web "$REVIEW_OPT_IN"
expect_release 'opted-in review web can skip migrations explicitly' 0 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-web "$REVIEW_OPT_IN" EBWIKI_RUN_RELEASE_MIGRATIONS=false
expect_release 'opted-in review rejects an invalid migration flag' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-web "$REVIEW_OPT_IN" EBWIKI_RUN_RELEASE_MIGRATIONS=yes
expect_release 'opted-in review maps skips migrations' 0 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-maps "$REVIEW_OPT_IN"
expect_release 'opted-in review maps still rejects migrations' 1 '' review \
  "$REVIEW_PROJECT" RAILWAY_SERVICE_NAME=ebwiki-maps "$REVIEW_OPT_IN" EBWIKI_RUN_RELEASE_MIGRATIONS=true

echo "All railway review config tests passed."
