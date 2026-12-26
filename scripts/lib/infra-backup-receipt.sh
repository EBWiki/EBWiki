#!/usr/bin/env bash
# Backup receipt gate: refuse a database change unless a fresh, complete backup
# of the exact target is on record. See infra/staging/MIGRATIONS_ROLLBACK.md.
set -euo pipefail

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
