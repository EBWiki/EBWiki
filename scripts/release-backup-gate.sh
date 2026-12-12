#!/usr/bin/env bash
# Run by the staging:migrate_with_backup_gate task (lib/staging_migration_gate.rb)
# when migrations are pending. Fetches the backup receipt that
# scripts/staging-db-snapshot.sh uploaded for this commit and exits non-zero
# unless the gate in scripts/lib/infra-backup-receipt.sh accepts it. A missing
# setting, a missing receipt or a refused receipt stops the deploy before
# db:migrate. BACKUP_GATE_DATABASE is the database Rails will migrate, passed in
# by the task. See infra/staging/MIGRATIONS_ROLLBACK.md.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/infra-backup-receipt.sh
source "$ROOT/scripts/lib/infra-backup-receipt.sh"

for name in BACKUP_GATE_DATABASE RAILWAY_GIT_COMMIT_SHA RAILWAY_PROJECT_ID RAILWAY_ENVIRONMENT_ID \
  BACKUP_EXPECTED_SERVICE_ID BACKUP_RECEIPT_R2_ENDPOINT BACKUP_RECEIPT_R2_BUCKET \
  BACKUP_RECEIPT_R2_ACCESS_KEY_ID BACKUP_RECEIPT_R2_SECRET_ACCESS_KEY; do
  [ -n "${!name:-}" ] || infra_backup_receipt_reject "$name is not set, so the backup receipt can't be checked" || exit 1
done
command -v jq >/dev/null 2>&1 || infra_backup_receipt_reject "jq is not installed" || exit 1

receipt="$(mktemp)"
trap 'rm -f "$receipt"' EXIT

key="$(infra_backup_receipt_revision_key "$RAILWAY_GIT_COMMIT_SHA")" || exit 1
infra_backup_receipt_fetch "$key" "$receipt" || exit 1

BACKUP_EXPECTED_PROVIDER="railway" \
  BACKUP_EXPECTED_PROJECT_ID="$RAILWAY_PROJECT_ID" \
  BACKUP_EXPECTED_ENVIRONMENT_ID="$RAILWAY_ENVIRONMENT_ID" \
  BACKUP_EXPECTED_DATABASE="$BACKUP_GATE_DATABASE" \
  BACKUP_EXPECTED_REVISION="$RAILWAY_GIT_COMMIT_SHA" \
  infra_backup_receipt_assert "$receipt"
