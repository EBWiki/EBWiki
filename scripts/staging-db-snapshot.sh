#!/usr/bin/env bash
# Stream a pg_dump of staging Postgres to R2 and upload a backup receipt next to
# it. The receipt is what infra_backup_receipt_assert checks before a database
# change (see infra/staging/MIGRATIONS_ROLLBACK.md).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/infra-railway.sh
source "$ROOT/scripts/lib/infra-railway.sh"
# shellcheck source=lib/infra-backup-receipt.sh
source "$ROOT/scripts/lib/infra-backup-receipt.sh"

: "${RAILWAY_TOKEN:?RAILWAY_TOKEN must be set (Doppler ebwiki/infra)}"
: "${R2_BUCKET_NAME:?R2_BUCKET_NAME must be set (Doppler ebwiki/infra)}"
: "${R2_S3_ENDPOINT:?R2_S3_ENDPOINT must be set (Doppler ebwiki/infra)}"
: "${AWS_ACCESS_KEY_ID:?AWS_ACCESS_KEY_ID must be set (Doppler ebwiki/infra)}"
: "${AWS_SECRET_ACCESS_KEY:?AWS_SECRET_ACCESS_KEY must be set (Doppler ebwiki/infra)}"
: "${BACKUP_CANDIDATE_REVISION:?BACKUP_CANDIDATE_REVISION must be set (the commit about to be deployed)}"
: "${BACKUP_PREVIOUS_IMAGE:?BACKUP_PREVIOUS_IMAGE must be set (the image running now, for an app rollback)}"
: "${BACKUP_PREVIOUS_SCHEMA_VERSION:?BACKUP_PREVIOUS_SCHEMA_VERSION must be set (the newest schema_migrations version now)}"
: "${BACKUP_RETENTION_DAYS:?BACKUP_RETENTION_DAYS must be set (how long the bucket keeps staging/db-snapshots/)}"

command -v aws >/dev/null 2>&1 || { echo "aws CLI is required for R2 upload." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "jq is required for the backup receipt." >&2; exit 1; }
if [ -z "${BACKUP_PG_RESTORE_LIST_CMD:-}" ]; then
  command -v pg_restore >/dev/null 2>&1 || {
    echo "pg_restore is required to check the archive (same major version as the server or newer)." >&2
    exit 1
  }
fi

ids="$(infra_railway_find_project_service_env)" || exit 1
read -r project_id _service_id environment_id <<<"$ids"
db_service_id="$(infra_railway_find_postgres_service_id)" || exit 1

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
# A random suffix keeps two runs in the same second from sharing keys.
run_id="${timestamp}-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"
object_key="staging/db-snapshots/${run_id}.dump"
receipt_key="${object_key%.dump}.receipt.json"
revision_receipt_key="$(infra_backup_receipt_revision_key "$BACKUP_CANDIDATE_REVISION")" || exit 1
receipt_out="${BACKUP_RECEIPT_OUT:-$ROOT/tmp/backup-receipts/${run_id}.json}"
mkdir -p "$(dirname "$receipt_out")"
export AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-auto}"
export INFRA_SNAPSHOT_OBJECT_KEY="$object_key"

export BACKUP_RECEIPT_PROVIDER="railway"
export BACKUP_RECEIPT_PROJECT_ID="$project_id"
export BACKUP_RECEIPT_ENVIRONMENT_ID="$environment_id"
export BACKUP_RECEIPT_SERVICE_ID="$db_service_id"
export BACKUP_RECEIPT_DATABASE="$STAGING_EXPECTED_POSTGRES_DB"
export BACKUP_RECEIPT_CANDIDATE_REVISION="$BACKUP_CANDIDATE_REVISION"
export BACKUP_RECEIPT_PREVIOUS_IMAGE="$BACKUP_PREVIOUS_IMAGE"
export BACKUP_RECEIPT_PREVIOUS_SCHEMA_VERSION="$BACKUP_PREVIOUS_SCHEMA_VERSION"
export BACKUP_RECEIPT_CREATED_AT
BACKUP_RECEIPT_CREATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
export BACKUP_RECEIPT_BUCKET="$R2_BUCKET_NAME"
export BACKUP_RECEIPT_OBJECT_KEY="$object_key"
export BACKUP_RECEIPT_ENCRYPTION="${BACKUP_ENCRYPTION:-R2 default encryption at rest}"
export BACKUP_RECEIPT_RETENTION_DAYS="$BACKUP_RETENTION_DAYS"
export BACKUP_RECEIPT_ACCESS="${BACKUP_ACCESS:-R2 credentials in Doppler ebwiki/infra only}"

workdir="$(mktemp -d)"
# The receipt is built, checked and uploaded from this run's own folder, so
# another run sharing BACKUP_RECEIPT_OUT can't swap it before the upload.
run_receipt="$workdir/receipt.json"
snapshot_state="failed"
receipt_publishing=""

infra_snapshot_finish() {
  local rc=$?
  if [ "$snapshot_state" = "complete" ]; then
    # Copy beside the target, then rename: two runs creating the same new
    # file with cp can fail ("File exists"), and a rename is atomic.
    { cp "$run_receipt" "${receipt_out}.tmp.$$" && mv -f "${receipt_out}.tmp.$$" "$receipt_out"; } || rc=1
  else
    infra_backup_receipt_write "$workdir" "$snapshot_state" "$receipt_out" || true
    echo "Snapshot ${snapshot_state}. Receipt with status ${snapshot_state}: ${receipt_out}" >&2
    [ "$rc" -ne 0 ] || rc=1
  fi
  rm -rf "$workdir"
  exit "$rc"
}
active_pid=""

# Stops a process and everything it started, children first.
infra_snapshot_kill_tree() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do
    infra_snapshot_kill_tree "$child"
  done
  kill -TERM "$1" 2>/dev/null || true
}

# Decides what a cancel during the receipt upload means. A receipt already in
# R2 describes a dump that passed every check, so the run stays complete to
# match it. A clear "not found" means it never landed. Any other lookup error
# leaves the outcome unknown: the local receipt says so (the gate refuses it)
# and the candidate is kept beside it so someone can compare it with R2.
infra_snapshot_reconcile_receipt() {
  local lookup_err rc=0
  lookup_err="$(aws s3api head-object --bucket "$R2_BUCKET_NAME" --key "$receipt_key" \
    --endpoint-url "$R2_S3_ENDPOINT" 2>&1 >/dev/null)" || rc=$?
  if [ "$rc" -eq 0 ]; then
    snapshot_state="complete"
    echo "Interrupted after the receipt was published; keeping it as complete." >&2
  elif grep -qE '\(404\)|Not Found|NoSuchKey' <<<"$lookup_err"; then
    snapshot_state="interrupted"
  else
    snapshot_state="unknown"
    cp "$run_receipt" "${receipt_out}.candidate" 2>/dev/null || true
    echo "Interrupted during the receipt upload and R2 couldn't be checked: ${lookup_err}" >&2
    echo "Compare ${receipt_out}.candidate with s3://${R2_BUCKET_NAME}/${receipt_key}." >&2
  fi
}

infra_snapshot_interrupt() {
  snapshot_state="interrupted"
  if [ -n "$active_pid" ]; then
    infra_snapshot_kill_tree "$active_pid"
    wait "$active_pid" 2>/dev/null || true
  fi
  if [ -n "$receipt_publishing" ]; then
    infra_snapshot_reconcile_receipt
  fi
  exit 130
}

# Runs a step in the background and waits for it, so a signal sent only to
# this script is handled at once and the step is stopped with it.
infra_snapshot_step() {
  local rc=0
  "$@" &
  active_pid=$!
  wait "$active_pid" || rc=$?
  active_pid=""
  return "$rc"
}

trap infra_snapshot_finish EXIT
trap infra_snapshot_interrupt INT TERM

infra_snapshot_stream() {
  if [ -n "${INFRA_SNAPSHOT_PIPE_CMD:-}" ]; then
    bash -c "$INFRA_SNAPSHOT_PIPE_CMD"
    return
  fi

  command -v railway >/dev/null 2>&1 || {
    echo "Railway CLI is required. Install from https://docs.railway.com/cli (pg_dump runs inside the Postgres service via railway ssh)." >&2
    exit 1
  }

  infra_railway_remote_postgres_pg_dump_shell "$STAGING_EXPECTED_POSTGRES_DB" | infra_railway_ssh \
    --project "$project_id" \
    --environment "$environment_id" \
    --service "$db_service_id" \
    -- bash -s
}

infra_snapshot_dump_and_upload() {
  infra_snapshot_stream | infra_backup_capture_stream "$workdir" \
    aws s3 cp - "s3://${R2_BUCKET_NAME}/${object_key}" \
    --endpoint-url "$R2_S3_ENDPOINT" \
    --only-show-errors
}

infra_snapshot_step infra_snapshot_dump_and_upload

# The stored object must be the bytes that were measured.
infra_snapshot_head_dump() {
  aws s3api head-object --bucket "$R2_BUCKET_NAME" --key "$object_key" \
    --endpoint-url "$R2_S3_ENDPOINT" --output json >"$workdir/head.json"
}
infra_snapshot_step infra_snapshot_head_dump
head_json="$(cat "$workdir/head.json")"
stored_size="$(jq -r '.ContentLength' <<<"$head_json")"
streamed_size="$(infra_backup_receipt_measurement "$workdir" size_bytes)"
[ "$stored_size" = "$streamed_size" ] || {
  echo "Stored object is ${stored_size} bytes, but ${streamed_size} bytes were streamed." >&2
  exit 1
}
export BACKUP_RECEIPT_OBJECT_VERSION
BACKUP_RECEIPT_OBJECT_VERSION="$(jq -r '.VersionId // ("etag:" + (.ETag | gsub("\""; "")))' <<<"$head_json")"

infra_backup_receipt_write "$workdir" "complete" "$run_receipt"

# Refuse to call it a backup unless the gate would accept this receipt. The
# clock is pinned to created_at: freshness is checked when a database change
# uses the receipt, so a slow dump is not marked failed here.
BACKUP_NOW="$(jq -r '.created_at | fromdateiso8601' "$run_receipt")" \
  BACKUP_EXPECTED_PROVIDER="$BACKUP_RECEIPT_PROVIDER" \
  BACKUP_EXPECTED_PROJECT_ID="$project_id" \
  BACKUP_EXPECTED_ENVIRONMENT_ID="$environment_id" \
  BACKUP_EXPECTED_SERVICE_ID="$db_service_id" \
  BACKUP_EXPECTED_DATABASE="$STAGING_EXPECTED_POSTGRES_DB" \
  BACKUP_EXPECTED_REVISION="$BACKUP_CANDIDATE_REVISION" \
  infra_backup_receipt_assert "$run_receipt"

infra_snapshot_upload_receipt() {
  infra_snapshot_step aws s3 cp "$run_receipt" "s3://${R2_BUCKET_NAME}/$1" \
    --endpoint-url "$R2_S3_ENDPOINT" \
    --content-type application/json \
    --only-show-errors
}

receipt_publishing=1
infra_snapshot_upload_receipt "$receipt_key"

# The pre-deploy gate reads only the by-revision copy. When two snapshots of the
# same commit overlap, keep the receipt already there only if the gate would
# accept it now and it is newer than this run's, so a slow run doesn't replace a
# fresher receipt. Only a missing object counts as "nothing there": any other
# read error stops the snapshot rather than overwriting what may be there.
existing_revision_receipt="$workdir/existing-revision-receipt.json"
revision_receipt_outcome="uploaded"
if infra_snapshot_step aws s3 cp "s3://${R2_BUCKET_NAME}/${revision_receipt_key}" "$existing_revision_receipt" \
  --endpoint-url "$R2_S3_ENDPOINT" --only-show-errors 2>"$workdir/existing-revision-receipt.err"; then
  if [[ "$(jq -r '.created_at // ""' "$existing_revision_receipt" 2>/dev/null)" > "$BACKUP_RECEIPT_CREATED_AT" ]] \
    && BACKUP_EXPECTED_PROVIDER="$BACKUP_RECEIPT_PROVIDER" \
      BACKUP_EXPECTED_PROJECT_ID="$project_id" \
      BACKUP_EXPECTED_ENVIRONMENT_ID="$environment_id" \
      BACKUP_EXPECTED_SERVICE_ID="$db_service_id" \
      BACKUP_EXPECTED_DATABASE="$STAGING_EXPECTED_POSTGRES_DB" \
      BACKUP_EXPECTED_REVISION="$BACKUP_CANDIDATE_REVISION" \
      infra_backup_receipt_assert "$existing_revision_receipt" 2>/dev/null; then
    revision_receipt_outcome="kept"
  fi
elif ! grep -qiE '404|Not Found|NoSuchKey' "$workdir/existing-revision-receipt.err"; then
  echo "Could not read ${revision_receipt_key} to compare receipts:" >&2
  cat "$workdir/existing-revision-receipt.err" >&2
  exit 1
fi

if [ "$revision_receipt_outcome" = "kept" ]; then
  echo "A newer valid receipt for this commit is already at ${revision_receipt_key}; left it in place." >&2
else
  infra_snapshot_upload_receipt "$revision_receipt_key"
fi

snapshot_state="complete"
echo "Uploaded staging Postgres snapshot to s3://${R2_BUCKET_NAME}/${object_key}"
echo "Uploaded backup receipt to s3://${R2_BUCKET_NAME}/${receipt_key} (local copy: ${receipt_out})"
if [ "$revision_receipt_outcome" = "uploaded" ]; then
  echo "Uploaded the same receipt to s3://${R2_BUCKET_NAME}/${revision_receipt_key}"
else
  echo "Kept the newer receipt already at s3://${R2_BUCKET_NAME}/${revision_receipt_key}"
fi
