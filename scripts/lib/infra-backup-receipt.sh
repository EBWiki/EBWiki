#!/usr/bin/env bash
# Backup receipt gate: refuse a database change unless a fresh, complete backup
# of the exact target is on record. See infra/staging/MIGRATIONS_ROLLBACK.md.
set -euo pipefail

# shellcheck source=infra-curl.sh
source "$(dirname "${BASH_SOURCE[0]}")/infra-curl.sh"

BACKUP_RECEIPT_SCHEMA="ebwiki-backup-receipt/v1"
BACKUP_RECEIPT_CLOCK_SKEW_SECONDS=300

infra_backup_receipt_reject() {
  echo "Backup gate refused: $*" >&2
  return 1
}

infra_backup_receipt_require_expected() {
  local name
  for name in BACKUP_EXPECTED_PROVIDER BACKUP_EXPECTED_PROJECT_ID \
    BACKUP_EXPECTED_ENVIRONMENT_ID BACKUP_EXPECTED_SERVICE_ID \
    BACKUP_EXPECTED_DATABASE BACKUP_EXPECTED_REVISION; do
    [ -n "${!name:-}" ] || infra_backup_receipt_reject "$name is not set" || return 1
  done
}

# Prints the first problem with the receipt's shape, or nothing when it is valid.
infra_backup_receipt_shape_problem() {
  jq -r --arg schema "$BACKUP_RECEIPT_SCHEMA" '
    . as $r
    | def text($path): ($r | getpath($path) | type) == "string" and ($r | getpath($path) | length) > 0;
    [
      (if .schema != $schema then "schema is not \($schema)" else empty end),
      (if .status != "complete" then "backup status is \(.status // "missing"), not complete" else empty end),
      (["provider"], ["project_id"], ["environment_id"], ["service_id"], ["database"],
       ["candidate_revision"], ["previous_image"], ["previous_schema_version"], ["created_at"],
       ["storage", "bucket"], ["storage", "object_key"], ["storage", "object_version"],
       ["storage", "sha256"], ["storage", "encryption"], ["storage", "access"]
       | select(text(.) | not) | "\(join(".")) is missing or empty"),
      (if (.storage.size_bytes | type) != "number" or .storage.size_bytes <= 0
       then "storage.size_bytes must be a positive number" else empty end),
      (if (.storage.sha256 | type) == "string" and (.storage.sha256 | test("^[0-9a-f]{64}$") | not)
       then "storage.sha256 is not a 64-character hex digest" else empty end),
      (if (.storage.retention_days | type) != "number" or .storage.retention_days < 1
       then "storage.retention_days must be at least 1" else empty end),
      (if .archive_check.ok != true then "archive check (pg_restore --list) did not pass" else empty end),
      (if (.archive_check.table_count | type) != "number" or .archive_check.table_count < 1
       then "archive check found no tables" else empty end)
    ] | first // empty
  ' "$1"
}

# infra_backup_receipt_assert RECEIPT_FILE
# Expected target comes from BACKUP_EXPECTED_* variables. BACKUP_MAX_AGE_SECONDS
# (default 3600) sets freshness; BACKUP_NOW (epoch seconds) overrides the clock.
infra_backup_receipt_assert() {
  local receipt="${1:-}"
  local problem field expected actual created now age max_age

  infra_backup_receipt_require_expected || return 1

  [ -n "$receipt" ] && [ -s "$receipt" ] \
    || infra_backup_receipt_reject "no backup receipt at '${receipt}'" || return 1
  jq -e 'type == "object"' "$receipt" >/dev/null 2>&1 \
    || infra_backup_receipt_reject "receipt is not a JSON object" || return 1

  problem="$(infra_backup_receipt_shape_problem "$receipt")" \
    || infra_backup_receipt_reject "could not read the receipt fields" || return 1
  [ -z "$problem" ] || infra_backup_receipt_reject "$problem" || return 1

  for field in provider project_id environment_id service_id database; do
    expected="BACKUP_EXPECTED_$(tr '[:lower:]' '[:upper:]' <<<"$field")"
    actual="$(jq -r --arg f "$field" '.[$f]' "$receipt")"
    [ "$actual" = "${!expected}" ] \
      || infra_backup_receipt_reject "receipt is for $field '$actual', expected '${!expected}'" || return 1
  done

  actual="$(jq -r '.candidate_revision' "$receipt")"
  [ "$actual" = "$BACKUP_EXPECTED_REVISION" ] \
    || infra_backup_receipt_reject "receipt was taken for revision '$actual', expected '$BACKUP_EXPECTED_REVISION'" \
    || return 1

  created="$(jq -r '.created_at | fromdateiso8601' "$receipt" 2>/dev/null)" \
    || infra_backup_receipt_reject "created_at is not an ISO 8601 UTC time (YYYY-MM-DDTHH:MM:SSZ)" || return 1
  now="${BACKUP_NOW:-$(date -u +%s)}"
  max_age="${BACKUP_MAX_AGE_SECONDS:-3600}"
  age=$((now - created))
  [ "$age" -ge "-$BACKUP_RECEIPT_CLOCK_SKEW_SECONDS" ] \
    || infra_backup_receipt_reject "created_at is in the future" || return 1
  [ "$age" -le "$max_age" ] \
    || infra_backup_receipt_reject "backup is ${age}s old, older than ${max_age}s" || return 1

  echo "Backup gate passed: $(jq -r '.storage.object_key' "$receipt") (${age}s old)." >&2
}

# Key under which staging-db-snapshot.sh also stores the receipt for one
# commit, so the pre-deploy step can fetch it without listing the bucket.
infra_backup_receipt_revision_key() {
  local revision="$1"
  [[ "$revision" =~ ^[0-9a-f]{40}$ ]] \
    || infra_backup_receipt_reject "revision '${revision}' is not a full 40-character commit SHA" || return 1
  echo "staging/db-snapshots/by-revision/${revision}.receipt.json"
}

# Returns 0 when NEW_RECEIPT should replace EXISTING_RECEIPT at the by-revision pointer.
infra_backup_receipt_should_publish_revision() {
  local new="$1" existing="$2"
  local new_ts existing_ts new_key existing_key

  new_ts="$(jq -r '.created_at | fromdateiso8601' "$new" 2>/dev/null)" || return 0
  existing_ts="$(jq -r '.created_at | fromdateiso8601' "$existing" 2>/dev/null)" || return 0
  [ "$new_ts" -gt "$existing_ts" ] && return 0
  [ "$new_ts" -lt "$existing_ts" ] && return 1
  new_key="$(jq -r '.storage.object_key' "$new")"
  existing_key="$(jq -r '.storage.object_key' "$existing")"
  [[ "$new_key" > "$existing_key" ]]
}

# infra_backup_receipt_publish_revision RECEIPT_FILE KEY BUCKET ENDPOINT
# Uploads to the by-revision pointer only when the key is missing or this receipt is
# newer (same created_at: lexicographically larger storage.object_key wins).
# Prints "uploaded" when it wrote the object, "skipped" when a newer receipt stays.
infra_backup_receipt_publish_revision() {
  local receipt="$1" key="$2" bucket="$3" endpoint="$4" tmp existing

  tmp="$(mktemp)"
  if aws s3 cp "s3://${bucket}/${key}" "$tmp" \
    --endpoint-url "$endpoint" --only-show-errors 2>/dev/null && [ -s "$tmp" ]; then
    if jq -e 'type == "object"' "$tmp" >/dev/null 2>&1 \
      && ! infra_backup_receipt_should_publish_revision "$receipt" "$tmp"; then
      rm -f "$tmp"
      echo "Left the existing by-revision receipt (it is newer than this run)." >&2
      printf '%s\n' skipped
      return 0
    fi
  fi
  rm -f "$tmp"
  aws s3 cp "$receipt" "s3://${bucket}/${key}" \
    --endpoint-url "$endpoint" \
    --content-type application/json \
    --only-show-errors
  printf '%s\n' uploaded
}

# SHA-256 of an empty request body. R2 requires x-amz-content-sha256 on every
# SigV4 request, and older curl releases don't add it on their own.
BACKUP_RECEIPT_EMPTY_BODY_SHA256="e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

# infra_backup_receipt_fetch KEY OUT_FILE
# Downloads one object from R2 with a SigV4-signed GET (curl --aws-sigv4), using
# BACKUP_RECEIPT_R2_* (a read-only token). The key pair goes to curl on stdin
# through infra_curl_k, never on the command line. Any HTTP error, including
# 404, refuses.
infra_backup_receipt_fetch() {
  local key="$1" out="$2" url
  url="${BACKUP_RECEIPT_R2_ENDPOINT%/}/${BACKUP_RECEIPT_R2_BUCKET}/${key}"
  printf 'user = "%s:%s"\n' "$BACKUP_RECEIPT_R2_ACCESS_KEY_ID" "$BACKUP_RECEIPT_R2_SECRET_ACCESS_KEY" \
    | infra_curl_k --max-time 30 --aws-sigv4 "aws:amz:auto:s3" \
      --header "x-amz-content-sha256: ${BACKUP_RECEIPT_EMPTY_BODY_SHA256}" \
      --output "$out" "$url" \
    || infra_backup_receipt_reject "could not fetch backup receipt ${key}" || return 1
}

# infra_backup_receipt_verify_archive RECEIPT_FILE ARCHIVE_FILE
# Checks that a downloaded archive matches the receipt's size and checksum.
infra_backup_receipt_verify_archive() {
  local receipt="$1" archive="$2" size digest

  [ -s "$archive" ] || infra_backup_receipt_reject "archive '${archive}' is missing or empty" || return 1
  size="$(wc -c <"$archive" | tr -d ' ')"
  digest="$(sha256sum "$archive" | cut -d ' ' -f 1)"

  [ "$size" = "$(jq -r '.storage.size_bytes' "$receipt")" ] \
    || infra_backup_receipt_reject "archive is ${size} bytes, receipt says $(jq -r '.storage.size_bytes' "$receipt")" \
    || return 1
  [ "$digest" = "$(jq -r '.storage.sha256' "$receipt")" ] \
    || infra_backup_receipt_reject "archive checksum does not match the receipt" || return 1
}

# infra_backup_capture_stream WORKDIR UPLOAD_CMD [ARGS...]
# Reads a pg_dump -Fc stream on stdin and passes it, unchanged, to UPLOAD_CMD.
# While the bytes go by it records, in WORKDIR: size_bytes, sha256, table_count
# and list_status (the exit status of the archive listing). The listing runs
# BACKUP_PG_RESTORE_LIST_CMD (default: pg_restore --list). The dump is never
# written to disk. Returns non-zero when the upload or a reader fails. A failed
# listing is recorded, not returned, so the receipt can show it.
infra_backup_capture_stream() {
  local workdir="$1"
  shift
  local list_cmd="${BACKUP_PG_RESTORE_LIST_CMD:-pg_restore --list}"
  local upload_pid size_pid hash_pid list_pid status=0

  mkfifo "$workdir/upload.fifo" "$workdir/size.fifo" "$workdir/hash.fifo" "$workdir/list.fifo"

  "$@" <"$workdir/upload.fifo" &
  upload_pid=$!
  wc -c <"$workdir/size.fifo" | tr -d ' ' >"$workdir/size_bytes" &
  size_pid=$!
  sha256sum <"$workdir/hash.fifo" | cut -d ' ' -f 1 >"$workdir/sha256" &
  hash_pid=$!
  {
    rc=0
    bash -c "$list_cmd" >"$workdir/toc" || rc=$?
    echo "$rc" >"$workdir/list_status"
    # The listing may stop after the table of contents; keep reading so the
    # other readers still get every byte.
    cat >/dev/null
  } <"$workdir/list.fifo" &
  list_pid=$!

  tee "$workdir/upload.fifo" "$workdir/size.fifo" "$workdir/hash.fifo" >"$workdir/list.fifo" || status=1
  wait "$upload_pid" || status=1
  wait "$size_pid" || status=1
  wait "$hash_pid" || status=1
  wait "$list_pid" || status=1

  # A table's entry has catalog 1259 (pg_class) and the description TABLE.
  # TABLE DATA and TABLE ATTACH entries have catalog 0, so they don't count,
  # and a schema named DATA can't hide a table.
  awk '$2 == "1259" && $4 == "TABLE" { n++ } END { print n + 0 }' "$workdir/toc" >"$workdir/table_count"
  return "$status"
}

# Prints one measurement that infra_backup_capture_stream left in WORKDIR, or
# nothing when it is missing.
infra_backup_receipt_measurement() {
  local file="$1/$2"
  if [ -s "$file" ]; then
    head -n 1 "$file"
  fi
}

# infra_backup_receipt_write WORKDIR STATUS OUT_FILE
# Writes a receipt from the BACKUP_RECEIPT_* variables and the measurements in
# WORKDIR. A missing value is written as null, so a receipt for a failed or
# interrupted backup can still be read, and the gate refuses it.
infra_backup_receipt_write() {
  local workdir="$1" status="$2" out="$3"

  jq -n \
    --arg schema "$BACKUP_RECEIPT_SCHEMA" \
    --arg status "$status" \
    --arg provider "${BACKUP_RECEIPT_PROVIDER:-}" \
    --arg project_id "${BACKUP_RECEIPT_PROJECT_ID:-}" \
    --arg environment_id "${BACKUP_RECEIPT_ENVIRONMENT_ID:-}" \
    --arg service_id "${BACKUP_RECEIPT_SERVICE_ID:-}" \
    --arg database "${BACKUP_RECEIPT_DATABASE:-}" \
    --arg candidate_revision "${BACKUP_RECEIPT_CANDIDATE_REVISION:-}" \
    --arg previous_image "${BACKUP_RECEIPT_PREVIOUS_IMAGE:-}" \
    --arg previous_schema_version "${BACKUP_RECEIPT_PREVIOUS_SCHEMA_VERSION:-}" \
    --arg created_at "${BACKUP_RECEIPT_CREATED_AT:-}" \
    --arg bucket "${BACKUP_RECEIPT_BUCKET:-}" \
    --arg object_key "${BACKUP_RECEIPT_OBJECT_KEY:-}" \
    --arg object_version "${BACKUP_RECEIPT_OBJECT_VERSION:-}" \
    --arg encryption "${BACKUP_RECEIPT_ENCRYPTION:-}" \
    --arg retention_days "${BACKUP_RECEIPT_RETENTION_DAYS:-}" \
    --arg access "${BACKUP_RECEIPT_ACCESS:-}" \
    --arg size_bytes "$(infra_backup_receipt_measurement "$workdir" size_bytes)" \
    --arg sha256 "$(infra_backup_receipt_measurement "$workdir" sha256)" \
    --arg list_status "$(infra_backup_receipt_measurement "$workdir" list_status)" \
    --arg table_count "$(infra_backup_receipt_measurement "$workdir" table_count)" '
    def text: if . == "" then null else . end;
    def number: if . == "" then null else (tonumber? // null) end;
    {
      schema: $schema,
      status: $status,
      provider: ($provider | text),
      project_id: ($project_id | text),
      environment_id: ($environment_id | text),
      service_id: ($service_id | text),
      database: ($database | text),
      candidate_revision: ($candidate_revision | text),
      previous_image: ($previous_image | text),
      previous_schema_version: ($previous_schema_version | text),
      created_at: ($created_at | text),
      storage: {
        bucket: ($bucket | text),
        object_key: ($object_key | text),
        object_version: ($object_version | text),
        size_bytes: ($size_bytes | number),
        sha256: ($sha256 | text),
        encryption: ($encryption | text),
        retention_days: ($retention_days | number),
        access: ($access | text)
      },
      archive_check: {
        tool: "pg_restore --list",
        ok: ($list_status == "0"),
        table_count: ($table_count | number)
      }
    }' >"$out"
}
