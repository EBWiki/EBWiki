# Staging cutover: migrations vs image `ebwiki/ebwiki:184`

**PR Manager** runs cutover from the PR Manager machine. Before OpenTofu apply, **`scripts/staging-apply.sh`** invokes **`scripts/staging-db-snapshot.sh`**, which streams **`pg_dump -Fc`** from **inside the Railway Postgres service** (`railway ssh` on **`Postgres`**, `postgres:17` with **`POSTGRES_*`** env). This works while the app still runs image **`ebwiki/ebwiki:184`** (no client tools there). The dump uploads to **`staging/db-snapshots/<timestamp>-<random>.dump`** on the bootstrap R2 bucket (the script prints the full key; older snapshots are named `<timestamp>.dump`) (credentials from **`doppler run --project ebwiki --config infra`**). The dump is never written to disk on the PR Manager machine; only the small measurement files for the backup receipt go to a temporary folder, which the script deletes.

After snapshot, confirm the stream is a valid archive (lists tables). Use the full key the snapshot script printed, or one from the listing below:

```bash
doppler run --project ebwiki --config infra -- sh -ec '
  key="staging/db-snapshots/<timestamp>-<random>.dump"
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

### Writing the receipt

`scripts/staging-db-snapshot.sh` writes the receipt. While the dump streams to R2 it measures the size and SHA-256 and runs `pg_restore --list` on the same bytes; the dump is still never written to disk. After the upload it reads the stored object's size and ETag back from R2 and stops if the size differs. It then writes the receipt, runs the gate on it (with the clock set to `created_at`, so a slow dump isn't marked failed; freshness counts from the start of the dump and is checked when a database change uses the receipt), and uploads it next to the dump as `staging/db-snapshots/<timestamp>-<random>.receipt.json`. The dump is `<timestamp>-<random>.dump`; the random part keeps two runs started in the same second apart. A local copy goes to `BACKUP_RECEIPT_OUT` (default `tmp/backup-receipts/<timestamp>-<random>.json`). Stopping the script, even with a signal sent to it alone, stops whichever step is running (the dump and upload, the size check or the receipt upload) and leaves a receipt marked `interrupted`. The one exception: if the receipt had already reached R2, the local copy stays `complete` to match it, because that receipt was only written after the dump passed every check. If R2 can't be checked at that moment, the local receipt says `unknown` (the gate refuses it), the would-be receipt is kept as `<BACKUP_RECEIPT_OUT>.candidate`, and the script prints the R2 key to compare it with. The receipt is built and uploaded from the run's own temporary folder and copied to `BACKUP_RECEIPT_OUT` at the end, so two runs pointed at the same local path still upload their own receipts. If `pg_restore --list` fails, its own error message is shown.

The operator sets four values the script can't find out by itself. It refuses to start without them:

| Variable | What to put |
| --- | --- |
| `BACKUP_CANDIDATE_REVISION` | The commit about to be deployed. |
| `BACKUP_PREVIOUS_IMAGE` | The image running now, for an app-only rollback. |
| `BACKUP_PREVIOUS_SCHEMA_VERSION` | The newest `schema_migrations` version now. |
| `BACKUP_RETENTION_DAYS` | How long the bucket keeps `staging/db-snapshots/`. |

`BACKUP_ENCRYPTION` and `BACKUP_ACCESS` override the default wording for those two receipt fields.

The `pg_restore` on the operator's machine has to be the server's major version or newer (the Postgres service runs `postgres:17`). An older one can't list the archive, so the snapshot fails and its receipt says `failed`. If the dump, the upload or the size check fails, or the run is stopped, the local receipt says `failed` or `interrupted`, no receipt is uploaded, and the script exits non-zero. The remote dump script also refuses any database other than `STAGING_EXPECTED_POSTGRES_DB`, so the receipt's `database` is the one that was dumped.

`staging-apply.sh` calls the snapshot script, so it now needs the four variables too.

Still to do: `release-tasks.sh` doesn't call the gate before `db:migrate` yet, and the restore rehearsal on staging hasn't been run. A `pg_restore --list` pass is not proof that a restore works.

Tests: `./scripts/test/infra-backup-receipt-test.sh` (the gate, the stream capture and the receipt writer, with made-up data) and `./scripts/test/infra-backup-snapshot-test.sh` (the real snapshot script with mock Railway and R2, then a throwaway local Postgres with made-up rows: real `pg_dump`, real `pg_restore --list`, and a restore into a second database with matching row counts). Run the second one as a user other than root, because Postgres refuses to start as root.

## Restore from R2 (inside Railway)

List snapshots:

```bash
doppler run --project ebwiki --config infra -- \
  aws s3 ls "s3://${R2_BUCKET_NAME}/staging/db-snapshots/" --endpoint-url "${R2_S3_ENDPOINT}"
```

Restore (destructive; use only when rolling back a failed migrate). Set **`CONFIRM_RESTORE`** to the Railway **project id** (printed by the script), and ensure the snapshot object exists:

```bash
doppler run --project ebwiki --config infra -- \
  env CONFIRM_RESTORE="<project-id>" ./scripts/staging-db-restore.sh staging/db-snapshots/<timestamp>-<random>.dump
```

The restore script takes any full key, so older `<timestamp>.dump` snapshots still restore the same way.

Restore runs **`pg_restore --single-transaction --exit-on-error`** on the Postgres service and refuses unless **`POSTGRES_DB`** matches **`STAGING_EXPECTED_POSTGRES_DB`** ( **`ebwiki`** in **`infra`**, set at bootstrap).

After restore, redeploy image **`ebwiki/ebwiki:184`** if needed.
