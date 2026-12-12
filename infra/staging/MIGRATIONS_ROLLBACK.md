# Staging cutover: migrations vs image `ebwiki/ebwiki:184`

**PR Manager** runs cutover from the PR Manager machine. Before OpenTofu apply, **`scripts/staging-apply.sh`** invokes **`scripts/staging-db-snapshot.sh`**, which streams **`pg_dump -Fc`** from **inside the Railway Postgres service** (`railway ssh` on **`Postgres`**, `postgres:17` with **`POSTGRES_*`** env). This works while the app still runs image **`ebwiki/ebwiki:184`** (no client tools there). The dump uploads to **`staging/db-snapshots/<timestamp>.dump`** on the bootstrap R2 bucket (credentials from **`doppler run --project ebwiki --config infra`**). Nothing is written under **`/tmp`** on the PR Manager machine.

After snapshot, confirm the stream is a valid archive (lists tables):

```bash
doppler run --project ebwiki --config infra -- sh -ec '
  key="staging/db-snapshots/<timestamp>.dump"
  aws s3 cp "s3://${R2_BUCKET_NAME}/${key}" - --endpoint-url "${R2_S3_ENDPOINT}" | pg_restore --list | head
'
```

If **`pg_restore --list`** fails or shows no tables, do not apply. Fix the snapshot path (or switch to Railway volume backups) before cutover.

Image **`ebwiki/ebwiki:184`** and **`main`** both ship the same **56** files under **`db/migrate`**, including **`20260428164616_remove_case_foreign_key_from_polymorphic_links`** and **`20260428201731_add_tsv_to_cases`**. The cutover runs **no new migrations**; **`release-tasks.sh`** should report nothing pending at deploy time.

**Rollback:** Do **not** run **`db:rollback`** as part of this rollback. Rolling back migrations would undo schema that image 184 already expects. If a migrate step fails anyway, restore the R2 snapshot, then redeploy the previous Railway image or commit as needed.

## Backup receipt gate (in progress, GKT-462)

`scripts/lib/infra-backup-receipt.sh` checks a backup receipt before any database change. `infra_backup_receipt_assert RECEIPT_FILE` refuses unless the receipt (schema `ebwiki-backup-receipt/v1`):

- has `status` `complete` (not `failed`, `interrupted` or missing);
- names the same `provider`, `project_id`, `environment_id`, `service_id` and `database` as the caller's `BACKUP_EXPECTED_*` variables, and the same `candidate_revision` as `BACKUP_EXPECTED_REVISION`;
- records `previous_image` and `previous_schema_version`, so the app image and the schema can be rolled back separately;
- was created no more than `BACKUP_MAX_AGE_SECONDS` ago (default 3600) and not in the future;
- records the stored object (`storage.bucket`, `object_key`, `object_version`), a positive `size_bytes`, a SHA-256 checksum, the encryption, the retention in days and who can read it;
- shows that `pg_restore --list` passed and found at least one table.

`infra_backup_receipt_verify_archive RECEIPT_FILE ARCHIVE_FILE` checks a downloaded archive against the receipt's size and checksum. If any `BACKUP_EXPECTED_*` variable is unset, the gate refuses.

Not wired in yet: `staging-db-snapshot.sh` doesn't write a receipt, and `release-tasks.sh` doesn't call the gate before `db:migrate`. A `pg_restore --list` pass is not proof that a restore works; the restore rehearsal is still to come. Offline tests with made-up receipts: `./scripts/test/infra-backup-receipt-test.sh`.

## Restore from R2 (inside Railway)

List snapshots:

```bash
doppler run --project ebwiki --config infra -- \
  aws s3 ls "s3://${R2_BUCKET_NAME}/staging/db-snapshots/" --endpoint-url "${R2_S3_ENDPOINT}"
```

Restore (destructive; use only when rolling back a failed migrate). Set **`CONFIRM_RESTORE`** to the Railway **project id** (printed by the script), and ensure the snapshot object exists:

```bash
doppler run --project ebwiki --config infra -- \
  env CONFIRM_RESTORE="<project-id>" ./scripts/staging-db-restore.sh staging/db-snapshots/<timestamp>.dump
```

Restore runs **`pg_restore --single-transaction --exit-on-error`** on the Postgres service and refuses unless **`POSTGRES_DB`** matches **`STAGING_EXPECTED_POSTGRES_DB`** ( **`ebwiki`** in **`infra`**, set at bootstrap).

After restore, redeploy image **`ebwiki/ebwiki:184`** if needed.
