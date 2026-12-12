#!/usr/bin/env bash
# Tests for scripts/staging-db-snapshot.sh and its backup receipt.
# Integration: the real script with mock Railway, R2 (aws) and a made-up dump.
# End to end: a throwaway local Postgres with made-up rows, a real pg_dump and
# pg_restore, then a restore into a second database. Set BACKUP_E2E_REQUIRED=1
# to fail instead of skipping when no local Postgres server can be started.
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
cleanup() {
  if [ -n "${pg_data:-}" ] && [ -f "$pg_data/postmaster.pid" ]; then
    "$pg_bin/pg_ctl" -D "$pg_data" -m immediate stop >/dev/null 2>&1 || true
  fi
  rm -rf "$tmpdir"
}
trap cleanup EXIT

mockbin="$tmpdir/bin"
mkdir -p "$mockbin"

cat >"$mockbin/curl" <<'CURL'
#!/usr/bin/env bash
cat >/dev/null
printf '%s' "$RAILWAY_MOCK_RESPONSE"
CURL

cat >"$mockbin/aws" <<'AWS'
#!/usr/bin/env bash
# Mock R2: objects live in $AWS_STORE, named after the last part of the key.
set -euo pipefail
echo "$*" >>"$AWS_STORE/calls.log"
if [ "$1 $2" = "s3 cp" ] && [ "$3" = "-" ]; then
  [ -z "${AWS_FAIL_UPLOAD:-}" ] || { cat >/dev/null; echo "upload failed (mock)" >&2; exit 1; }
  cat >"$AWS_STORE/$(basename "$4")"
  exit 0
fi
if [ "$1 $2" = "s3 cp" ] && [[ "$3" == s3://* ]]; then
  [ -z "${AWS_FAIL_GET:-}" ] || { echo "fatal error: An error occurred (500) when calling the GetObject operation (mock)" >&2; exit 1; }
  [ -f "$AWS_STORE/$(basename "$3")" ] \
    || { echo "fatal error: An error occurred (404) when calling the HeadObject operation: Not Found" >&2; exit 1; }
  cp "$AWS_STORE/$(basename "$3")" "$4"
  exit 0
fi
if [ "$1 $2" = "s3 cp" ]; then
  # Simulates an upload that hangs before anything lands.
  [ -z "${AWS_RECEIPT_SLEEP_FIRST:-}" ] || sleep "$AWS_RECEIPT_SLEEP_FIRST"
  cp "$3" "$AWS_STORE/$(basename "$4")"
  # Simulates an upload that has landed but whose command hasn't returned.
  [ -z "${AWS_RECEIPT_SLEEP:-}" ] || sleep "$AWS_RECEIPT_SLEEP"
  exit 0
fi
if [ "$1 $2" = "s3api head-object" ]; then
  [ -z "${AWS_HEAD_SLEEP:-}" ] || sleep "$AWS_HEAD_SLEEP"
  key=""
  while [ $# -gt 0 ]; do
    [ "$1" = "--key" ] && key="$2"
    shift
  done
  case "$key" in
    *.receipt.json)
      [ -z "${AWS_HEAD_FAIL_RECEIPT:-}" ] || { echo "Could not connect to the endpoint URL (mock)" >&2; exit 255; }
      ;;
  esac
  if [ ! -e "$AWS_STORE/$(basename "$key")" ]; then
    echo "An error occurred (404) when calling the HeadObject operation: Not Found" >&2
    exit 254
  fi
  size="$(wc -c <"$AWS_STORE/$(basename "$key")" | tr -d ' ')"
  jq -n --argjson size "${AWS_HEAD_SIZE:-$size}" '{ContentLength: $size, ETag: "\"0f1e2d3c\""}'
  exit 0
fi
echo "mock aws: unexpected args: $*" >&2
exit 1
AWS
chmod +x "$mockbin/curl" "$mockbin/aws"

export PATH="$mockbin:$PATH"
export RAILWAY_TOKEN="test-token"
export RAILWAY_MOCK_RESPONSE
RAILWAY_MOCK_RESPONSE="$(jq -n '{
  data: {projects: {edges: [{node: {
    id: "p1", name: "ebwiki",
    environments: {edges: [{node: {id: "e1", name: "production"}}]},
    services: {edges: [{node: {id: "s1", name: "ebwiki"}}, {node: {id: "db1", name: "Postgres"}}]}
  }}]}}
}')"
export R2_BUCKET_NAME="test-bucket"
export R2_S3_ENDPOINT="https://r2.example"
export AWS_ACCESS_KEY_ID="key"
export AWS_SECRET_ACCESS_KEY="secret"
export BACKUP_CANDIDATE_REVISION="0123456789abcdef0123456789abcdef01234567"
export BACKUP_PREVIOUS_IMAGE="ebwiki/ebwiki:184"
export BACKUP_PREVIOUS_SCHEMA_VERSION="20260428201731"
export BACKUP_RETENTION_DAYS="30"

export BACKUP_EXPECTED_PROVIDER="railway"
export BACKUP_EXPECTED_PROJECT_ID="p1"
export BACKUP_EXPECTED_ENVIRONMENT_ID="e1"
export BACKUP_EXPECTED_SERVICE_ID="db1"
export BACKUP_EXPECTED_DATABASE="railway"
export BACKUP_EXPECTED_REVISION="$BACKUP_CANDIDATE_REVISION"

toc_fixture="$ROOT/scripts/test/fixtures/backup-pg-restore-list.txt"
fake_list_cmd="cat >/dev/null; cat '$toc_fixture'"

# run_snapshot NAME [VAR=value...]: runs the real script in a fresh mock store.
# Sets run_status, store and receipt_out.
run_snapshot() {
  local name="$1"
  shift
  store="$tmpdir/$name/r2"
  receipt_out="$tmpdir/$name/receipt.json"
  mkdir -p "$store"
  run_status=0
  env AWS_STORE="$store" BACKUP_RECEIPT_OUT="$receipt_out" "$@" \
    "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/$name/out.log" 2>&1 || run_status=$?
}

# --- Integration: the real script with mocks ---------------------------------

head -c 200000 /dev/urandom >"$tmpdir/made-up.dump"

run_snapshot ok BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
  INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'"
[ "$run_status" -eq 0 ] || fail "snapshot should succeed: $(cat "$tmpdir/ok/out.log")"
dump_file="$(find "$store" -name '*.dump')"
receipt_file="$(find "$store" -name '*Z-*.receipt.json')"
[ -n "$dump_file" ] && [ -n "$receipt_file" ] || fail "expected a dump and a receipt in R2"
[ "${receipt_file%.receipt.json}" = "${dump_file%.dump}" ] || fail "receipt is not stored next to its dump"
pass "uploads the dump and a receipt next to it"
cmp -s "$tmpdir/made-up.dump" "$dump_file" || fail "stored dump differs from the stream"
cmp -s "$receipt_out" "$receipt_file" || fail "local receipt differs from the uploaded one"
pass "stores the streamed bytes unchanged and keeps a local copy of the receipt"
infra_backup_receipt_assert "$receipt_file" 2>/dev/null || fail "gate should accept the uploaded receipt"
infra_backup_receipt_verify_archive "$receipt_file" "$dump_file" || fail "stored dump should match the receipt"
pass "the gate accepts the receipt, and the stored dump matches its size and checksum"
jq -e '.service_id == "db1" and .database == "railway" and .storage.object_version == "etag:0f1e2d3c"
  and .storage.retention_days == 30 and .previous_image == "ebwiki/ebwiki:184"
  and .archive_check.table_count == 2' "$receipt_file" >/dev/null \
  || fail "receipt fields are wrong: $(cat "$receipt_file")"
pass "receipt names the Postgres service, database, object version, retention and previous image"
grep -q "s3://test-bucket/staging/db-snapshots/by-revision/${BACKUP_CANDIDATE_REVISION}.receipt.json" "$store/calls.log" \
  || fail "expected the receipt to be uploaded under by-revision/<commit>"
cmp -s "$receipt_out" "$store/${BACKUP_CANDIDATE_REVISION}.receipt.json" || fail "by-revision receipt differs"
pass "also uploads the receipt under by-revision/<commit>, where the pre-deploy step looks for it"

# by-revision NAME CREATED_AT [VAR=value...]: seeds the store with a copy of the
# ok run's receipt dated CREATED_AT, then runs a snapshot of the same commit.
by_revision() {
  local name="$1" created_at="$2"
  shift 2
  mkdir -p "$tmpdir/$name/r2"
  jq --arg t "$created_at" '.created_at = $t | .marker = "already there"' "$tmpdir/ok/receipt.json" \
    >"$tmpdir/$name/r2/${BACKUP_CANDIDATE_REVISION}.receipt.json"
  run_snapshot "$name" BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
    INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" "$@"
}
seeded() {
  jq -e '.marker == "already there"' "$tmpdir/$1/r2/${BACKUP_CANDIDATE_REVISION}.receipt.json" >/dev/null
}

by_revision by-revision-newer "$(date -u -d '+60 seconds' +%Y-%m-%dT%H:%M:%SZ)"
[ "$run_status" -eq 0 ] || fail "snapshot should succeed when a newer receipt is there"
seeded by-revision-newer || fail "a newer valid by-revision receipt was replaced"
grep -q "Kept the newer receipt" "$tmpdir/by-revision-newer/out.log" || fail "log should say the receipt was kept"
pass "keeps a newer by-revision receipt the gate accepts, and says so"

by_revision by-revision-older "2000-01-01T00:00:00Z"
[ "$run_status" -eq 0 ] || fail "snapshot should succeed when an older receipt is there"
! seeded by-revision-older || fail "an older by-revision receipt should be replaced"
by_revision by-revision-future "2099-01-01T00:00:00Z"
[ "$run_status" -eq 0 ] || fail "snapshot should succeed when a future-dated receipt is there"
! seeded by-revision-future || fail "a future-dated receipt the gate rejects should be replaced"
pass "replaces an older receipt, and a future-dated one the gate would reject"

by_revision by-revision-read-error "2000-01-01T00:00:00Z" AWS_FAIL_GET=1
[ "$run_status" -ne 0 ] || fail "a read error on the by-revision receipt should fail the snapshot"
seeded by-revision-read-error || fail "a read error must not overwrite the by-revision receipt"
grep -q "Could not read" "$tmpdir/by-revision-read-error/out.log" || fail "missing read-error message"
pass "a read error other than not-found stops the snapshot and leaves the receipt alone"
if grep -q -- "--key .*\.receipt\.json" "$store/calls.log" || ! grep -q "head-object" "$store/calls.log"; then
  fail "expected one head-object call, on the dump"
fi
pass "checks the stored object's size before writing the receipt"

run_snapshot slow BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" BACKUP_MAX_AGE_SECONDS=0 \
  INFRA_SNAPSHOT_PIPE_CMD="sleep 2; cat '$tmpdir/made-up.dump'"
[ "$run_status" -eq 0 ] || fail "a dump that outlasts BACKUP_MAX_AGE_SECONDS should still finish: $(cat "$tmpdir/slow/out.log")"
jq -e '.status == "complete"' "$receipt_out" >/dev/null || fail "slow snapshot receipt should be complete"
pass "a dump that takes longer than the freshness window still gets a complete receipt"

run_snapshot no-revision BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
  INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" BACKUP_CANDIDATE_REVISION=
[ "$run_status" -ne 0 ] || fail "snapshot should refuse to start without a candidate revision"
grep -q "BACKUP_CANDIDATE_REVISION must be set" "$tmpdir/no-revision/out.log" || fail "missing revision message"
[ ! -e "$store/calls.log" ] || fail "nothing should be uploaded without a candidate revision"
pass "refuses to start without the candidate revision, before any upload"

run_snapshot upload-fails BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
  INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" AWS_FAIL_UPLOAD=1
[ "$run_status" -ne 0 ] || fail "snapshot should fail when the upload fails"
[ -z "$(find "$store" -name '*.receipt.json')" ] || fail "no receipt should be uploaded after a failed upload"
jq -e '.status == "failed"' "$receipt_out" >/dev/null || fail "local receipt should say failed"
pass "a failed upload leaves a local receipt marked failed and uploads none"
if infra_backup_receipt_assert "$receipt_out" 2>/dev/null; then
  fail "gate should refuse the receipt of a failed upload"
fi
pass "the gate refuses the receipt of a failed upload"

run_snapshot dump-fails BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
  INFRA_SNAPSHOT_PIPE_CMD="head -c 1000 '$tmpdir/made-up.dump'; exit 3"
[ "$run_status" -ne 0 ] || fail "snapshot should fail when pg_dump fails part way"
[ -z "$(find "$store" -name '*.receipt.json')" ] || fail "no receipt should be uploaded after a failed dump"
jq -e '.status == "failed"' "$receipt_out" >/dev/null || fail "local receipt should say failed"
pass "a dump that fails part way leaves a receipt marked failed"

run_snapshot size-mismatch BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" \
  INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" AWS_HEAD_SIZE=1
[ "$run_status" -ne 0 ] || fail "snapshot should fail when the stored size differs"
grep -q "Stored object is 1 bytes" "$tmpdir/size-mismatch/out.log" || fail "missing size mismatch message"
jq -e '.status == "failed"' "$receipt_out" >/dev/null || fail "local receipt should say failed"
pass "a stored object of the wrong size fails the snapshot"

run_snapshot list-fails INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" \
  BACKUP_PG_RESTORE_LIST_CMD="cat >/dev/null; echo 'pg_restore: error: unsupported version (1.16) in file header' >&2; exit 1"
[ "$run_status" -ne 0 ] || fail "snapshot should fail when pg_restore --list fails"
grep -q "archive check" "$tmpdir/list-fails/out.log" || fail "missing archive check message"
jq -e '.status == "failed" and .archive_check.ok == false' "$receipt_out" >/dev/null \
  || fail "local receipt should say failed with a failed archive check"
grep -q "unsupported version (1.16) in file header" "$tmpdir/list-fails/out.log" \
  || fail "pg_restore's own error should reach the operator"
pass "an archive that pg_restore cannot list fails the snapshot (for example an older pg_restore)"

mkdir -p "$tmpdir/interrupted/r2"
setsid env AWS_STORE="$tmpdir/interrupted/r2" BACKUP_RECEIPT_OUT="$tmpdir/interrupted/receipt.json" \
  BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" INFRA_SNAPSHOT_PIPE_CMD="printf PGDMP; sleep 20" \
  "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/interrupted/out.log" 2>&1 &
snapshot_pid=$!
for _ in $(seq 1 50); do
  [ -s "$tmpdir/interrupted/r2/calls.log" ] && break
  sleep 0.1
done
kill -TERM -- "-$snapshot_pid"
interrupted_status=0
wait "$snapshot_pid" || interrupted_status=$?
[ "$interrupted_status" -ne 0 ] || fail "an interrupted snapshot should not exit 0"
jq -e '.status == "interrupted"' "$tmpdir/interrupted/receipt.json" >/dev/null \
  || fail "local receipt should say interrupted: $(cat "$tmpdir/interrupted/receipt.json" 2>&1)"
pass "an interrupted snapshot leaves a receipt marked interrupted"

# A TERM sent only to the script (not its process group) still stops the dump.
mkdir -p "$tmpdir/parent-term/r2"
env AWS_STORE="$tmpdir/parent-term/r2" BACKUP_RECEIPT_OUT="$tmpdir/parent-term/receipt.json" \
  BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" INFRA_SNAPSHOT_PIPE_CMD="printf PGDMP; sleep 30" \
  "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/parent-term/out.log" 2>&1 &
snapshot_pid=$!
for _ in $(seq 1 50); do
  [ -s "$tmpdir/parent-term/r2/calls.log" ] && break
  sleep 0.1
done
term_started="$(date +%s)"
kill -TERM "$snapshot_pid"
parent_term_status=0
wait "$snapshot_pid" || parent_term_status=$?
term_took=$(($(date +%s) - term_started))
[ "$parent_term_status" -ne 0 ] || fail "a cancelled snapshot should not exit 0"
[ "$term_took" -le 5 ] || fail "cancelling took ${term_took}s; the dump kept running"
jq -e '.status == "interrupted"' "$tmpdir/parent-term/receipt.json" >/dev/null \
  || fail "local receipt should say interrupted after a TERM to the script alone"
[ -z "$(find "$tmpdir/parent-term/r2" -name '*.receipt.json')" ] || fail "no receipt should be uploaded after a cancel"
pass "a TERM sent only to the script stops the dump at once and leaves an interrupted receipt"

# Two runs at the same time keep their dumps and receipts apart.
head -c 200000 /dev/urandom >"$tmpdir/made-up-2.dump"
mkdir -p "$tmpdir/concurrent/r2"
concurrent_pids=()
for n in 1 2; do
  dump="$tmpdir/made-up.dump"
  [ "$n" = 2 ] && dump="$tmpdir/made-up-2.dump"
  env AWS_STORE="$tmpdir/concurrent/r2" BACKUP_RECEIPT_OUT="$tmpdir/concurrent/receipt-$n.json" \
    BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" INFRA_SNAPSHOT_PIPE_CMD="cat '$dump'" \
    "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/concurrent/out-$n.log" 2>&1 &
  concurrent_pids+=("$!")
done
for pid in "${concurrent_pids[@]}"; do
  wait "$pid" || fail "both concurrent snapshots should succeed"
done
[ "$(find "$tmpdir/concurrent/r2" -name '*.dump' | wc -l)" -eq 2 ] || fail "expected two separate dumps"
[ "$(find "$tmpdir/concurrent/r2" -name '*Z-*.receipt.json' | wc -l)" -eq 2 ] || fail "expected two receipts"
for receipt in "$tmpdir"/concurrent/r2/*Z-*.receipt.json; do
  infra_backup_receipt_verify_archive "$receipt" "${receipt%.receipt.json}.dump" \
    || fail "a receipt was paired with the wrong dump"
done
pass "two snapshots started together each store their own dump and matching receipt"

# term_snapshot NAME VAR=value...: starts the real script, waits for its first
# call to the mock bucket matching WAIT_FOR, sends TERM to the script alone,
# and sets term_status and term_took.
term_snapshot() {
  local name="$1" wait_for="$2" pid
  shift 2
  mkdir -p "$tmpdir/$name/r2"
  env AWS_STORE="$tmpdir/$name/r2" BACKUP_RECEIPT_OUT="$tmpdir/$name/receipt.json" \
    BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" "$@" \
    "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/$name/out.log" 2>&1 &
  pid=$!
  for _ in $(seq 1 100); do
    grep -q -- "$wait_for" "$tmpdir/$name/r2/calls.log" 2>/dev/null && break
    sleep 0.1
  done
  sleep 0.3
  local started
  started="$(date +%s)"
  kill -TERM "$pid"
  term_status=0
  wait "$pid" || term_status=$?
  term_took=$(($(date +%s) - started))
}

term_snapshot slow-head "head-object" INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" AWS_HEAD_SLEEP=30
[ "$term_status" -ne 0 ] || fail "a cancel during the size check should not exit 0"
[ "$term_took" -le 5 ] || fail "cancelling during the size check took ${term_took}s"
jq -e '.status == "interrupted"' "$tmpdir/slow-head/receipt.json" >/dev/null \
  || fail "a cancel during the size check should leave an interrupted receipt"
pass "a TERM during the stored-size check stops it at once and leaves an interrupted receipt"

term_snapshot published "receipt.json" INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" AWS_RECEIPT_SLEEP=30
[ "$term_took" -le 5 ] || fail "cancelling after the receipt landed took ${term_took}s"
remote_receipt="$(find "$tmpdir/published/r2" -name '*Z-*.receipt.json')"
[ -n "$remote_receipt" ] || fail "the mock should have stored the receipt before the cancel"
jq -e '.status == "complete"' "$tmpdir/published/receipt.json" >/dev/null \
  || fail "the local receipt should stay complete when the receipt was already published"
cmp -s "$remote_receipt" "$tmpdir/published/receipt.json" || fail "local and published receipts differ"
pass "a TERM after the receipt is published keeps the local receipt complete, matching R2"

term_snapshot unknown "receipt.json" INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" \
  AWS_RECEIPT_SLEEP=30 AWS_HEAD_FAIL_RECEIPT=1
[ "$term_status" -ne 0 ] || fail "a cancel with an unknown publication state should not exit 0"
jq -e '.status == "unknown"' "$tmpdir/unknown/receipt.json" >/dev/null \
  || fail "the local receipt should say unknown when R2 can't be checked"
remote_receipt="$(find "$tmpdir/unknown/r2" -name '*.receipt.json')"
cmp -s "$remote_receipt" "$tmpdir/unknown/receipt.json.candidate" \
  || fail "the candidate receipt should be kept for reconciliation"
grep -q "receipt.json.candidate" "$tmpdir/unknown/out.log" || fail "the operator should be told where the candidate is"
pass "a TERM when R2 can't be checked marks the receipt unknown and keeps the candidate"

term_snapshot not-landed "receipt.json" INFRA_SNAPSHOT_PIPE_CMD="cat '$tmpdir/made-up.dump'" \
  AWS_RECEIPT_SLEEP_FIRST=30
jq -e '.status == "interrupted"' "$tmpdir/not-landed/receipt.json" >/dev/null \
  || fail "a receipt that never reached R2 should leave the local receipt interrupted"
[ -z "$(find "$tmpdir/not-landed/r2" -name '*.receipt.json')" ] || fail "no receipt should be in R2"
pass "a TERM before the receipt reaches R2 leaves the local receipt interrupted"

# Two runs sharing one local receipt path still upload their own receipts.
mkdir -p "$tmpdir/shared-out/r2"
shared_pids=()
for n in 1 2; do
  dump="$tmpdir/made-up.dump"
  [ "$n" = 2 ] && dump="$tmpdir/made-up-2.dump"
  env AWS_STORE="$tmpdir/shared-out/r2" BACKUP_RECEIPT_OUT="$tmpdir/shared-out/receipt.json" \
    BACKUP_PG_RESTORE_LIST_CMD="$fake_list_cmd" INFRA_SNAPSHOT_PIPE_CMD="cat '$dump'" \
    "$ROOT/scripts/staging-db-snapshot.sh" >"$tmpdir/shared-out/out-$n.log" 2>&1 &
  shared_pids+=("$!")
done
for pid in "${shared_pids[@]}"; do
  wait "$pid" || fail "both snapshots sharing a local receipt path should succeed: $(cat "$tmpdir"/shared-out/out-*.log)"
done
[ "$(find "$tmpdir/shared-out/r2" -name '*Z-*.receipt.json' | wc -l)" -eq 2 ] || fail "expected two receipts"
for receipt in "$tmpdir"/shared-out/r2/*Z-*.receipt.json; do
  infra_backup_receipt_verify_archive "$receipt" "${receipt%.receipt.json}.dump" \
    || fail "a shared local receipt path paired a receipt with the wrong dump"
done
pass "two runs sharing BACKUP_RECEIPT_OUT each upload the receipt for their own dump"

# The remote dump script refuses a database other than the expected one.
(
  # shellcheck source=../lib/infra-railway.sh
  source "$ROOT/scripts/lib/infra-railway.sh"
  infra_railway_remote_postgres_pg_dump_shell railway >"$tmpdir/remote-dump.sh"
)
cat >"$mockbin/pg_dump" <<'PGDUMP'
#!/usr/bin/env bash
echo "dumped $*"
PGDUMP
chmod +x "$mockbin/pg_dump"
if POSTGRES_USER=u POSTGRES_PASSWORD=p POSTGRES_DB=other bash "$tmpdir/remote-dump.sh" >/dev/null 2>&1; then
  fail "remote dump should refuse another database"
fi
POSTGRES_USER=u POSTGRES_PASSWORD=p POSTGRES_DB=railway bash "$tmpdir/remote-dump.sh" | grep -q -- "-d railway" \
  || fail "remote dump should dump the expected database"
# shellcheck disable=SC2016 # the dollar sign is part of the database name
odd_name='staging$qa "x"'
(
  # shellcheck source=../lib/infra-railway.sh
  source "$ROOT/scripts/lib/infra-railway.sh"
  infra_railway_remote_postgres_pg_dump_shell "$odd_name" >"$tmpdir/remote-dump-odd.sh"
)
POSTGRES_USER=u POSTGRES_PASSWORD=p POSTGRES_DB="$odd_name" bash "$tmpdir/remote-dump-odd.sh" \
  | grep -qF -- "-d $odd_name" || fail "a database name with \$ and quotes should stay literal"
rm "$mockbin/pg_dump"
pass "the remote dump script refuses any database but the expected one"

# --- End to end: real Postgres, pg_dump, pg_restore and a restore ---------------

skip_e2e() {
  if [ "${BACKUP_E2E_REQUIRED:-}" = "1" ]; then
    fail "end-to-end test required but skipped: $*"
  fi
  echo "SKIP: end-to-end snapshot test ($*)"
  echo "All infra-backup-snapshot tests passed (end-to-end skipped)."
  exit 0
}

pg_bin="$(dirname "$(find /usr/lib/postgresql -path '*/bin/initdb' 2>/dev/null | sort -V | tail -n 1)")"
[ -x "$pg_bin/initdb" ] || skip_e2e "no initdb under /usr/lib/postgresql"
[ "$(id -u)" -ne 0 ] || skip_e2e "Postgres will not run as root; run this script as another user"
for tool in pg_dump pg_restore psql; do
  command -v "$tool" >/dev/null || skip_e2e "$tool is missing"
done

pg_data="$tmpdir/pgdata"
pg_sock="$tmpdir/pgsock"
pg_port=54329
mkdir -p "$pg_sock"
"$pg_bin/initdb" -D "$pg_data" -A trust -U postgres >/dev/null
"$pg_bin/pg_ctl" -D "$pg_data" -o "-k $pg_sock -p $pg_port -c listen_addresses=" \
  -l "$tmpdir/pg.log" -w start >/dev/null
psql_q() {
  psql -X -q -t -A -h "$pg_sock" -p "$pg_port" -U postgres "$@"
}
psql_q -c "CREATE DATABASE railway" >/dev/null
psql_q -d railway >/dev/null <<'SQL'
CREATE TABLE cases (id serial PRIMARY KEY, title text NOT NULL);
CREATE TABLE users (id serial PRIMARY KEY, email text NOT NULL);
INSERT INTO cases (title) SELECT 'Made-up case ' || n FROM generate_series(1, 250) AS n;
INSERT INTO users (email) SELECT 'tester' || n || '@example.test' FROM generate_series(1, 40) AS n;
SQL

run_snapshot e2e \
  INFRA_SNAPSHOT_PIPE_CMD="pg_dump -Fc --no-owner --no-acl -h '$pg_sock' -p $pg_port -U postgres -d railway"
[ "$run_status" -eq 0 ] || fail "end-to-end snapshot should succeed: $(cat "$tmpdir/e2e/out.log")"
dump_file="$(find "$store" -name '*.dump')"
receipt_file="$(find "$store" -name '*Z-*.receipt.json')"
infra_backup_receipt_assert "$receipt_file" 2>/dev/null || fail "gate should accept the end-to-end receipt"
infra_backup_receipt_verify_archive "$receipt_file" "$dump_file" || fail "end-to-end dump should match the receipt"
[ "$(jq -r '.archive_check.table_count' "$receipt_file")" = "2" ] || fail "real pg_restore --list should find 2 tables"
pass "end to end: a real pg_dump streams to R2 and its receipt passes the gate"

psql_q -c "CREATE DATABASE restore_check" >/dev/null
pg_restore --no-owner --no-acl --single-transaction --exit-on-error \
  -h "$pg_sock" -p "$pg_port" -U postgres -d restore_check "$dump_file"
counts() {
  psql_q -d "$1" -c "SELECT (SELECT count(*) FROM cases) || ' ' || (SELECT count(*) FROM users)"
}
[ "$(counts restore_check)" = "$(counts railway)" ] && [ "$(counts railway)" = "250 40" ] \
  || fail "restored row counts differ: $(counts restore_check) vs $(counts railway)"
pass "end to end: the stored dump restores into a fresh database with the same row counts"

echo "All infra-backup-snapshot tests passed."
