#!/usr/bin/env bash
# Offline tests for the backup receipt gate, using made-up receipts only.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/infra-backup-receipt.sh
source "$ROOT/scripts/lib/infra-backup-receipt.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "PASS: $*"
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

export BACKUP_EXPECTED_PROVIDER="railway"
export BACKUP_EXPECTED_PROJECT_ID="project-test"
export BACKUP_EXPECTED_ENVIRONMENT_ID="environment-test"
export BACKUP_EXPECTED_SERVICE_ID="postgres-test"
export BACKUP_EXPECTED_DATABASE="ebwiki"
export BACKUP_EXPECTED_REVISION="0123456789abcdef0123456789abcdef01234567"
export BACKUP_MAX_AGE_SECONDS=3600
export BACKUP_NOW=1796009600 # fixed clock: 2026-11-30T03:33:20Z

printf 'made-up pg_dump bytes\n' >"$tmpdir/archive.dump"
archive_size="$(wc -c <"$tmpdir/archive.dump" | tr -d ' ')"
archive_sha="$(sha256sum "$tmpdir/archive.dump" | cut -d ' ' -f 1)"

jq -n --arg size "$archive_size" --arg sha "$archive_sha" '{
  schema: "ebwiki-backup-receipt/v1",
  status: "complete",
  provider: "railway",
  project_id: "project-test",
  environment_id: "environment-test",
  service_id: "postgres-test",
  database: "ebwiki",
  candidate_revision: "0123456789abcdef0123456789abcdef01234567",
  previous_image: "ebwiki/ebwiki:184",
  previous_schema_version: "20260428201731",
  created_at: "2026-11-30T03:03:20Z",
  storage: {
    bucket: "test-bucket",
    object_key: "staging/db-snapshots/20261130T030320Z.dump",
    object_version: "v1",
    size_bytes: ($size | tonumber),
    sha256: $sha,
    encryption: "R2 default encryption at rest",
    retention_days: 30,
    access: "ebwiki/infra R2 credentials only"
  },
  archive_check: { tool: "pg_restore --list", ok: true, table_count: 42 }
}' >"$tmpdir/valid.json"

# variant NAME JQ_FILTER: write a receipt derived from the valid one.
variant() {
  jq "$2" "$tmpdir/valid.json" >"$tmpdir/$1.json"
}

expect_pass() {
  local label="$1"
  shift
  "$@" 2>/dev/null || fail "$label: gate should pass"
  pass "$label"
}

expect_refusal() {
  local label="$1" needle="$2" output
  shift 2
  if output="$("$@" 2>&1)"; then
    fail "$label: gate should refuse"
  fi
  grep -q -- "$needle" <<<"$output" || fail "$label: expected '$needle' in: $output"
  pass "$label"
}

expect_pass "accepts a fresh, complete receipt for the expected target" \
  infra_backup_receipt_assert "$tmpdir/valid.json"
expect_pass "accepts an archive that matches the receipt" \
  infra_backup_receipt_verify_archive "$tmpdir/valid.json" "$tmpdir/archive.dump"

# Missing or unreadable evidence
expect_refusal "refuses when no receipt path is given" "no backup receipt" \
  infra_backup_receipt_assert ""
expect_refusal "refuses a missing receipt file" "no backup receipt" \
  infra_backup_receipt_assert "$tmpdir/does-not-exist.json"
: >"$tmpdir/empty-file.json"
expect_refusal "refuses an empty receipt file" "no backup receipt" \
  infra_backup_receipt_assert "$tmpdir/empty-file.json"
printf 'not json' >"$tmpdir/garbage.json"
expect_refusal "refuses a receipt that is not JSON" "not a JSON object" \
  infra_backup_receipt_assert "$tmpdir/garbage.json"
variant wrong-schema '.schema = "something-else/v9"'
expect_refusal "refuses an unknown receipt schema" "schema is not" \
  infra_backup_receipt_assert "$tmpdir/wrong-schema.json"

# Failed or interrupted backups
variant failed '.status = "failed"'
expect_refusal "refuses a failed backup" "status is failed" \
  infra_backup_receipt_assert "$tmpdir/failed.json"
variant interrupted '.status = "interrupted"'
expect_refusal "refuses an interrupted backup" "status is interrupted" \
  infra_backup_receipt_assert "$tmpdir/interrupted.json"
variant no-status 'del(.status)'
expect_refusal "refuses a receipt with no status" "status is missing" \
  infra_backup_receipt_assert "$tmpdir/no-status.json"
variant archive-check-failed '.archive_check.ok = false'
expect_refusal "refuses when pg_restore --list did not pass" "archive check" \
  infra_backup_receipt_assert "$tmpdir/archive-check-failed.json"
variant no-tables '.archive_check.table_count = 0'
expect_refusal "refuses an archive with no tables" "found no tables" \
  infra_backup_receipt_assert "$tmpdir/no-tables.json"

# Empty or corrupt archives
variant zero-bytes '.storage.size_bytes = 0'
expect_refusal "refuses a zero-byte backup" "size_bytes must be a positive" \
  infra_backup_receipt_assert "$tmpdir/zero-bytes.json"
variant bad-digest '.storage.sha256 = "not-a-digest"'
expect_refusal "refuses a malformed checksum" "64-character hex" \
  infra_backup_receipt_assert "$tmpdir/bad-digest.json"
printf 'tampered bytes!!!!!!!\n' >"$tmpdir/corrupt.dump"
expect_refusal "refuses an archive whose checksum differs" "checksum does not match" \
  infra_backup_receipt_verify_archive "$tmpdir/valid.json" "$tmpdir/corrupt.dump"
printf 'short\n' >"$tmpdir/truncated.dump"
expect_refusal "refuses a truncated archive" "receipt says" \
  infra_backup_receipt_verify_archive "$tmpdir/valid.json" "$tmpdir/truncated.dump"
: >"$tmpdir/empty.dump"
expect_refusal "refuses an empty archive file" "missing or empty" \
  infra_backup_receipt_verify_archive "$tmpdir/valid.json" "$tmpdir/empty.dump"

# Wrong target
variant wrong-project '.project_id = "some-other-project"'
expect_refusal "refuses a receipt for another project" "project_id 'some-other-project'" \
  infra_backup_receipt_assert "$tmpdir/wrong-project.json"
variant wrong-environment '.environment_id = "production-env"'
expect_refusal "refuses a receipt for another environment" "environment_id" \
  infra_backup_receipt_assert "$tmpdir/wrong-environment.json"
variant wrong-service '.service_id = "redis-test"'
expect_refusal "refuses a receipt for another service" "service_id" \
  infra_backup_receipt_assert "$tmpdir/wrong-service.json"
variant wrong-database '.database = "ebwiki_neon_copy"'
expect_refusal "refuses a receipt for another database" "database 'ebwiki_neon_copy'" \
  infra_backup_receipt_assert "$tmpdir/wrong-database.json"
variant wrong-provider '.provider = "neon"'
expect_refusal "refuses a receipt from another provider" "provider 'neon'" \
  infra_backup_receipt_assert "$tmpdir/wrong-provider.json"
variant wrong-revision '.candidate_revision = "ffffffffffffffffffffffffffffffffffffffff"'
expect_refusal "refuses a receipt taken for another revision" "taken for revision" \
  infra_backup_receipt_assert "$tmpdir/wrong-revision.json"

# Freshness
variant stale '.created_at = "2026-11-30T01:00:00Z"'
expect_refusal "refuses a stale backup" "older than 3600s" \
  infra_backup_receipt_assert "$tmpdir/stale.json"
variant future '.created_at = "2026-11-30T05:00:00Z"'
expect_refusal "refuses a backup dated in the future" "in the future" \
  infra_backup_receipt_assert "$tmpdir/future.json"
variant bad-time '.created_at = "yesterday"'
expect_refusal "refuses an unreadable created_at" "ISO 8601" \
  infra_backup_receipt_assert "$tmpdir/bad-time.json"

# Required fields and policy
variant no-object-version 'del(.storage.object_version)'
expect_refusal "refuses a receipt with no object version" "storage.object_version is missing" \
  infra_backup_receipt_assert "$tmpdir/no-object-version.json"
variant no-previous-image '.previous_image = ""'
expect_refusal "refuses a receipt with no previous image" "previous_image is missing" \
  infra_backup_receipt_assert "$tmpdir/no-previous-image.json"
variant no-encryption 'del(.storage.encryption)'
expect_refusal "refuses a receipt that does not state encryption" "storage.encryption" \
  infra_backup_receipt_assert "$tmpdir/no-encryption.json"
variant no-retention '.storage.retention_days = 0'
expect_refusal "refuses a receipt with no retention" "retention_days" \
  infra_backup_receipt_assert "$tmpdir/no-retention.json"

# Fail closed when the caller does not say what the target is
expect_refusal "refuses when the expected target is not set" "BACKUP_EXPECTED_SERVICE_ID is not set" \
  env -u BACKUP_EXPECTED_SERVICE_ID bash -c \
  "source '$ROOT/scripts/lib/infra-backup-receipt.sh'; infra_backup_receipt_assert '$tmpdir/valid.json'"

# Capturing a dump stream and writing the receipt from it
toc_fixture="$ROOT/scripts/test/fixtures/backup-pg-restore-list.txt"
head -c 1048576 /dev/urandom >"$tmpdir/stream.dump" # bigger than a pipe buffer
stream_size="$(wc -c <"$tmpdir/stream.dump" | tr -d ' ')"
stream_sha="$(sha256sum "$tmpdir/stream.dump" | cut -d ' ' -f 1)"

upload_to() {
  cat >"$1"
}

export BACKUP_RECEIPT_PROVIDER="railway"
export BACKUP_RECEIPT_PROJECT_ID="project-test"
export BACKUP_RECEIPT_ENVIRONMENT_ID="environment-test"
export BACKUP_RECEIPT_SERVICE_ID="postgres-test"
export BACKUP_RECEIPT_DATABASE="ebwiki"
export BACKUP_RECEIPT_CANDIDATE_REVISION="0123456789abcdef0123456789abcdef01234567"
export BACKUP_RECEIPT_PREVIOUS_IMAGE="ebwiki/ebwiki:184"
export BACKUP_RECEIPT_PREVIOUS_SCHEMA_VERSION="20260428201731"
export BACKUP_RECEIPT_CREATED_AT="2026-11-30T03:03:20Z"
export BACKUP_RECEIPT_BUCKET="test-bucket"
export BACKUP_RECEIPT_OBJECT_KEY="staging/db-snapshots/20261130T030320Z.dump"
export BACKUP_RECEIPT_OBJECT_VERSION="etag:made-up"
export BACKUP_RECEIPT_ENCRYPTION="R2 default encryption at rest"
export BACKUP_RECEIPT_RETENTION_DAYS="30"
export BACKUP_RECEIPT_ACCESS="ebwiki/infra R2 credentials only"

mkdir "$tmpdir/capture-full"
BACKUP_PG_RESTORE_LIST_CMD="cat >/dev/null; cat '$toc_fixture'" \
  infra_backup_capture_stream "$tmpdir/capture-full" upload_to "$tmpdir/uploaded-full.dump" \
  <"$tmpdir/stream.dump" || fail "capture should succeed when every reader succeeds"
cmp -s "$tmpdir/stream.dump" "$tmpdir/uploaded-full.dump" || fail "uploaded bytes differ from the stream"
pass "capture passes the stream to the upload unchanged"
[ "$(cat "$tmpdir/capture-full/size_bytes")" = "$stream_size" ] \
  && [ "$(cat "$tmpdir/capture-full/sha256")" = "$stream_sha" ] \
  || fail "capture measured the wrong size or checksum"
pass "capture measures the size and checksum of the bytes it streamed"
[ "$(cat "$tmpdir/capture-full/table_count")" = "2" ] \
  || fail "expected 2 tables from the listing fixture, got $(cat "$tmpdir/capture-full/table_count")"
pass "capture counts TABLE entries, not TABLE DATA, in the pg_restore --list output"

count_tables_in() {
  local dir="$tmpdir/count-$1"
  mkdir "$dir"
  BACKUP_PG_RESTORE_LIST_CMD="cat >/dev/null; $2" \
    infra_backup_capture_stream "$dir" upload_to "$dir/uploaded.dump" <"$tmpdir/stream.dump"
  cat "$dir/table_count"
}
data_fixture="$ROOT/scripts/test/fixtures/backup-pg-restore-list-data-schema.txt"
[ "$(count_tables_in partitioned "cat '$data_fixture'")" = "3" ] \
  || fail "expected 3 tables (a partitioned table, its partition and DATA.flags), not TABLE ATTACH"
pass "capture counts a partition once and does not count its TABLE ATTACH entry"
[ "$(count_tables_in data-schema "grep -v public '$data_fixture'")" = "1" ] \
  || fail "a table in a schema named DATA should count"
pass "capture counts a table in a schema named DATA"

mkdir "$tmpdir/capture-early"
BACKUP_PG_RESTORE_LIST_CMD="head -c 5 >/dev/null; cat '$toc_fixture'" \
  infra_backup_capture_stream "$tmpdir/capture-early" upload_to "$tmpdir/uploaded-early.dump" \
  <"$tmpdir/stream.dump" || fail "capture should succeed when the listing stops reading early"
cmp -s "$tmpdir/stream.dump" "$tmpdir/uploaded-early.dump" \
  || fail "a listing that stops early cut the upload short"
pass "a listing that stops reading early does not cut the upload short"

infra_backup_receipt_write "$tmpdir/capture-full" complete "$tmpdir/written.json"
expect_pass "a receipt written from a capture passes the gate" \
  infra_backup_receipt_assert "$tmpdir/written.json"
expect_pass "the uploaded archive matches the written receipt" \
  infra_backup_receipt_verify_archive "$tmpdir/written.json" "$tmpdir/uploaded-full.dump"

mkdir "$tmpdir/capture-bad-list"
BACKUP_PG_RESTORE_LIST_CMD="cat >/dev/null; echo 'pg_restore: error: unsupported version (1.16) in file header' >&2; exit 1" \
  infra_backup_capture_stream "$tmpdir/capture-bad-list" upload_to "$tmpdir/uploaded-bad-list.dump" \
  <"$tmpdir/stream.dump" || fail "a failed listing is recorded, not returned"
infra_backup_receipt_write "$tmpdir/capture-bad-list" complete "$tmpdir/bad-list.json"
expect_refusal "refuses a receipt whose archive could not be listed" "archive check" \
  infra_backup_receipt_assert "$tmpdir/bad-list.json"

mkdir "$tmpdir/capture-bad-upload"
if BACKUP_PG_RESTORE_LIST_CMD="cat >/dev/null; cat '$toc_fixture'" \
  infra_backup_capture_stream "$tmpdir/capture-bad-upload" false <"$tmpdir/stream.dump" 2>/dev/null; then
  fail "capture should fail when the upload fails"
fi
pass "capture fails when the upload fails"

mkdir "$tmpdir/capture-none"
infra_backup_receipt_write "$tmpdir/capture-none" interrupted "$tmpdir/partial.json"
jq -e '.status == "interrupted" and .storage.size_bytes == null and .archive_check.ok == false' \
  "$tmpdir/partial.json" >/dev/null || fail "partial receipt has the wrong shape"
pass "a receipt for an interrupted backup is readable and records no size"
expect_refusal "refuses the receipt of an interrupted backup" "status is interrupted" \
  infra_backup_receipt_assert "$tmpdir/partial.json"

# --- Pre-deploy helpers: receipt key, database name, signed fetch -----------

[ "$(infra_backup_receipt_revision_key 0123456789abcdef0123456789abcdef01234567)" \
  = "staging/db-snapshots/by-revision/0123456789abcdef0123456789abcdef01234567.receipt.json" ] \
  || fail "wrong by-revision key"
pass "the by-revision key is built from the full commit SHA"
expect_refusal "refuses a short or odd revision as a key" "not a full 40-character commit SHA" \
  infra_backup_receipt_revision_key "0123abc"
expect_refusal "refuses a revision that could escape the key prefix" "not a full 40-character commit SHA" \
  infra_backup_receipt_revision_key "../../etc/passwd"

fetchbin="$tmpdir/fetchbin"
mkdir -p "$fetchbin"
cat >"$fetchbin/curl" <<'CURL'
#!/usr/bin/env bash
# Mock curl: records argv and the config read from stdin, serves $FETCH_BODY.
printf '%s\n' "$*" >"$FETCH_LOG.argv"
cat >"$FETCH_LOG.stdin"
out=""
while [ $# -gt 0 ]; do
  [ "$1" = "--output" ] && out="$2"
  shift
done
[ -n "${FETCH_BODY:-}" ] || { echo "curl: (22) The requested URL returned error: 404" >&2; exit 22; }
printf '%s' "$FETCH_BODY" >"$out"
CURL
chmod +x "$fetchbin/curl"
(
  export PATH="$fetchbin:$PATH" FETCH_LOG="$tmpdir/fetch" FETCH_BODY='{"ok":true}'
  export BACKUP_RECEIPT_R2_ENDPOINT="https://r2.example/" BACKUP_RECEIPT_R2_BUCKET="made-up-bucket"
  export BACKUP_RECEIPT_R2_ACCESS_KEY_ID="made-up-key-id" BACKUP_RECEIPT_R2_SECRET_ACCESS_KEY="made-up-secret"
  infra_backup_receipt_fetch "staging/db-snapshots/by-revision/x.receipt.json" "$tmpdir/fetched.json" \
    || fail "fetch should succeed"
  [ "$(cat "$tmpdir/fetched.json")" = '{"ok":true}' ] || fail "fetched body differs"
  grep -q -- "--aws-sigv4 aws:amz:auto:s3" "$tmpdir/fetch.argv" || fail "fetch is not SigV4-signed"
  grep -q -- "x-amz-content-sha256: e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" \
    "$tmpdir/fetch.argv" || fail "fetch does not send the empty-body checksum header R2 requires"
  grep -q -- "https://r2.example/made-up-bucket/staging/db-snapshots/by-revision/x.receipt.json" "$tmpdir/fetch.argv" \
    || fail "fetch URL is wrong: $(cat "$tmpdir/fetch.argv")"
  ! grep -q "made-up-secret" "$tmpdir/fetch.argv" || fail "the secret key is on curl's command line"
  grep -q 'user = "made-up-key-id:made-up-secret"' "$tmpdir/fetch.stdin" || fail "credentials not passed on stdin"
  pass "fetch signs a GET for the exact key, sends the checksum header, and passes the key pair on stdin"
  FETCH_BODY=""
  if infra_backup_receipt_fetch "staging/db-snapshots/by-revision/x.receipt.json" "$tmpdir/missing.json" \
    2>"$tmpdir/fetch.err"; then
    fail "fetch should fail on a 404"
  fi
  grep -q "could not fetch backup receipt" "$tmpdir/fetch.err" || fail "missing fetch refusal message"
  pass "fetch refuses when the receipt is not there (404)"
)

echo "All infra-backup-receipt tests passed."
