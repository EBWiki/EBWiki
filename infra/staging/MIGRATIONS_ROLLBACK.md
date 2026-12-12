# Staging cutover: migrations vs image `ebwiki/ebwiki:184`

For when and how to roll back the app or recover the database after a deploy, see [`ROLLBACK_PROTOCOL.md`](ROLLBACK_PROTOCOL.md).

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

`scripts/staging-db-snapshot.sh` writes the receipt. While the dump streams to R2 it measures the size and SHA-256 and runs `pg_restore --list` on the same bytes; the dump is still never written to disk. After the upload it reads the stored object's size and ETag back from R2 and stops if the size differs. It then writes the receipt, runs the gate on it (with the clock set to `created_at`, so a slow dump isn't marked failed; freshness counts from the start of the dump and is checked when a database change uses the receipt), and uploads it twice: next to the dump as `staging/db-snapshots/<timestamp>-<random>.receipt.json`, and as `staging/db-snapshots/by-revision/<commit>.receipt.json`, where the pre-deploy step looks for it. If a newer receipt for the same commit is already there (two snapshots overlapped) and the gate would accept it now, the script leaves it in place and says so; an older receipt, or one the gate would refuse, is replaced. If reading the existing by-revision receipt fails for any reason other than "not found", or the by-revision upload fails, the first copy stays beside the dump, the script exits non-zero, and the gate, which reads only the by-revision copy, doesn't see this run's receipt. The dump is `<timestamp>-<random>.dump`; the random part keeps two runs started in the same second apart. A local copy goes to `BACKUP_RECEIPT_OUT` (default `tmp/backup-receipts/<timestamp>-<random>.json`). Stopping the script, even with a signal sent to it alone, stops whichever step is running (the dump and upload, the size check or the receipt upload) and leaves a receipt marked `interrupted`. The one exception: if the receipt had already reached R2, the local copy stays `complete` to match it, because that receipt was only written after the dump passed every check. If R2 can't be checked at that moment, the local receipt says `unknown` (the gate refuses it), the would-be receipt is kept as `<BACKUP_RECEIPT_OUT>.candidate`, and the script prints the R2 key to compare it with. The receipt is built and uploaded from the run's own temporary folder and copied to `BACKUP_RECEIPT_OUT` at the end, so two runs pointed at the same local path still upload their own receipts. If `pg_restore --list` fails, its own error message is shown.

The operator sets four values the script can't find out by itself. It refuses to start without them:

| Variable | What to put |
| --- | --- |
| `BACKUP_CANDIDATE_REVISION` | The full 40-character SHA of the commit about to be deployed. |
| `BACKUP_PREVIOUS_IMAGE` | The image running now, for an app-only rollback. |
| `BACKUP_PREVIOUS_SCHEMA_VERSION` | The newest `schema_migrations` version now. |
| `BACKUP_RETENTION_DAYS` | How long the bucket keeps `staging/db-snapshots/`. |

`BACKUP_ENCRYPTION` and `BACKUP_ACCESS` override the default wording for those two receipt fields.

The `pg_restore` on the operator's machine has to be the server's major version or newer (the Postgres service runs `postgres:17`). An older one can't list the archive, so the snapshot fails and its receipt says `failed`. If the dump, the upload or the size check fails, or the run is stopped, the local receipt says `failed` or `interrupted`, no receipt is uploaded, and the script exits non-zero. The remote dump script also refuses any database other than `STAGING_EXPECTED_POSTGRES_DB`, so the receipt's `database` is the one that was dumped.

`staging-apply.sh` calls the snapshot script, so it now needs the four variables too.

### The gate before `db:migrate`

Railway deploys staging on every push to `main`, and the pre-deploy step (`release-tasks.sh`, run through `doppler run --project ebwiki --config stg`) is what runs `db:migrate`. So the gate runs there, not in `staging-apply.sh`, which isn't on that path.

In staging, `release-tasks.sh` runs `rails staging:migrate_with_backup_gate` instead of `db:migrate` (`lib/staging_migration_gate.rb`). The task first asks Rails whether any migration is pending, with a read-only check (`migration_context.needs_migration?`, which doesn't create `schema_migrations` or `ar_internal_metadata`). When nothing is pending, it stops there and doesn't run `db:migrate` at all, so a migration rolled back by hand during the deploy isn't silently reapplied. When migrations are pending, it runs `scripts/release-backup-gate.sh` and runs `db:migrate` only if the gate passes.

The task passes the gate the database Rails is about to migrate, as Rails resolves it from `DATABASE_URL` (a `?database=` query parameter wins over the path, and the name is unescaped). If `BACKUP_EXPECTED_DATABASE` is set and names a different database, the task refuses before calling the gate.

The script fetches `staging/db-snapshots/by-revision/$RAILWAY_GIT_COMMIT_SHA.receipt.json` from R2 with a SigV4-signed `curl` GET and runs `infra_backup_receipt_assert` on it. It expects provider `railway`, `RAILWAY_PROJECT_ID`, `RAILWAY_ENVIRONMENT_ID`, the Postgres service in `BACKUP_EXPECTED_SERVICE_ID`, that database, and the commit being deployed. A refusal stops the deploy before any migration runs, and Railway keeps the running deployment.

It needs these variables in Doppler `ebwiki/stg`. If any are missing, the gate stops the deploy before it runs pending migrations:

| Variable | What it is |
| --- | --- |
| `BACKUP_EXPECTED_SERVICE_ID` | The Railway id of the staging Postgres service (not a secret). |
| `BACKUP_RECEIPT_R2_ENDPOINT` | The R2 S3 endpoint, as in `R2_S3_ENDPOINT`. |
| `BACKUP_RECEIPT_R2_BUCKET` | The bucket the snapshots go to, as in `R2_BUCKET_NAME`. |
| `BACKUP_RECEIPT_R2_ACCESS_KEY_ID`, `BACKUP_RECEIPT_R2_SECRET_ACCESS_KEY` | A read-only R2 token for that bucket. Don't reuse the `ebwiki/infra` write token. |

Open question for Mark before these are created: as written, the read token can read every object in the bucket, including the database dumps, and both the pre-deploy step and the web process load `stg`. Publishing receipts to a separate receipts-only bucket would let the token read receipts and nothing else. That is a storage and credentials decision, so it isn't built here.

The key pair goes to `curl` on standard input (`infra_curl_k`), never on its command line, and the request sends the empty-body `x-amz-content-sha256` header that R2 requires. `Dockerfile.railway` installs `jq` for the gate. Outside staging, `release-tasks.sh` runs `db:migrate` as before.

Operator order for a deploy that migrates. The receipt has to name the exact commit Railway deploys, and a squash or merge commit on `main` has a different SHA from the PR's head:

1. Merge the PR. Railway's first deploy of the new `main` commit finds no receipt for it and stops before migrating; the old deployment keeps serving.
2. Run `staging-db-snapshot.sh` with `BACKUP_CANDIDATE_REVISION` set to the full SHA of that `main` commit.
3. Redeploy that commit in Railway within `BACKUP_MAX_AGE_SECONDS` (default one hour). The gate now finds the receipt and the migration runs.

Snapshotting before the merge only works for a merge that keeps the PR's head SHA (a fast-forward). Any new commit needs a new snapshot.

Still to do: the restore rehearsal on staging hasn't been run, and no scrub task exists yet to gate. A `pg_restore --list` pass is not proof that a restore works.

Tests: `./scripts/test/infra-backup-receipt-test.sh` (the gate, the stream capture, the receipt writer and the signed fetch, with made-up data), `spec/scripts/release_tasks_spec.rb` (`release-tasks.sh` with stub `bundle` and `curl`: no receipt, a failed or wrong-target receipt, or missing settings stop the deploy before `db:migrate`) and `./scripts/test/infra-backup-snapshot-test.sh` (the real snapshot script with mock Railway and R2, then a throwaway local Postgres with made-up rows: real `pg_dump`, real `pg_restore --list`, and a restore into a second database with matching row counts). Run the second one as a user other than root, because Postgres refuses to start as root.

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
