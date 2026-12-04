# Staging rollback protocol (GKT-462)

Status: **draft, not yet rehearsed.** This covers the EBWiki staging app on
Railway (project `ebwiki`, the `ebwiki` web service and its Postgres service).
It reuses the backup receipt (`scripts/lib/infra-backup-receipt.sh`), the
snapshot script (`scripts/staging-db-snapshot.sh`) and the restore script
(`scripts/staging-db-restore.sh`). See `MIGRATIONS_ROLLBACK.md` for how those
work.

There are two kinds of rollback, and they're done separately:

- **App rollback:** run the previous image again. The database isn't touched.
- **Data recovery:** restore the database from a backup. This overwrites
  everything written since that backup.

Start with an app rollback. Do a data recovery only when the data or schema
itself is wrong.

## Roles

| Role | Who | Does |
| --- | --- | --- |
| Executor | The agent or person who ran the deploy, or whoever is on the Linear ticket for it | Decides which rollback, runs it, writes the record below |
| Verifier | Someone other than the executor | Reruns the matching "Verifying …" checks below and signs off in the ticket |
| Approver | Mark | Approves every data recovery before it runs (it is destructive) |

An app rollback on staging needs no approval: it's quick to undo by
redeploying the newer image.

## Triggers

Roll back when any of these happens after a deploy:

1. The pre-deploy step fails (`release-tasks.sh` exits non-zero). Railway keeps
   the old deployment running, so usually nothing needs rolling back. Record it
   and fix forward.
2. `/up` fails its health check, or the new deployment crashes.
3. A page that worked before the deploy now returns an error: the home page,
   one case page, search, or sign-in.
4. Data looks wrong: cases missing or duplicated, counts that changed when the
   deploy shouldn't have changed them, or text visibly mangled.

Triggers 1 to 3 call for an **app rollback**. Trigger 4 calls for a **data
recovery**, unless the cause is a display bug that an app rollback fixes.

## App rollback

1. Find the previous image or commit. The backup receipt for the deploy records
   it as `previous_image`; the Railway deployment list also shows it.
2. Compatibility check: if the deploy ran migrations, the old code now meets
   the new schema. Read the migrations in the deploy (`git diff --stat
   <previous>..<candidate> -- db/migrate`):
   - Only added tables, or added nullable columns: the old code still works.
     Roll back the app only.
   - Renamed or dropped columns or tables, or changed column types: the old
     code may break on the new schema. Don't roll back the app alone. Either
     fix forward, or do a data recovery to the backup taken before the deploy
     and then roll back the app.
3. In the Railway dashboard, open the previous deployment of the `ebwiki`
   service and redeploy it.
4. Don't run `rails db:rollback`. A down migration may lose data and may not
   match what the old code expects.
5. Run the checks in "Verifying an app rollback".

## Data recovery

Only with Mark's approval, recorded in the ticket, naming the snapshot to
restore.

1. **Stop writes.** EBWiki has no read-only mode today. Stop the web service in
   Railway (remove its active deployment or scale it to zero), so no editor
   or background job writes while the restore runs. Design choice; not yet
   tried on staging.
2. **Take a fresh backup of the current state first**, with
   `scripts/staging-db-snapshot.sh`. If the restore goes wrong, this is how to
   get back to where you started. It also keeps whatever was written after the
   old backup.
3. **Check the backup you're restoring.** Download its receipt and the dump,
   then run `infra_backup_receipt_verify_archive RECEIPT DUMP`. The size and
   checksum have to match. Make sure the receipt's `project_id`,
   `environment_id`, `service_id` and `database` are the staging ones.
4. **Restore** with `scripts/staging-db-restore.sh <object key>`, which asks for
   `CONFIRM_RESTORE=<project id>` and refuses any database other than
   `STAGING_EXPECTED_POSTGRES_DB`. It restores in place with `pg_restore
   --clean`, which drops and recreates only the objects that are in the
   backup. **Don't use it when migrations since the backup added tables,
   sequences or other objects**: those survive the restore, and if one has a
   foreign key to a table in the backup, the restore aborts. For that case,
   restore into an empty database instead: drop and recreate the staging
   database **under its configured name** (`STAGING_EXPECTED_POSTGRES_DB`),
   then restore into it. Don't restore into a differently named database and
   repoint `DATABASE_URL`: the snapshot and restore scripts and the receipt
   gate would all keep pointing at the old name. That is a separate
   destructive step: it needs Mark's approval naming it, the same target
   checks, and isn't scripted yet.
5. **Deploy the matching app.** Deploy the image named in the restored
   receipt's `previous_image`, which matches the schema in that backup
   (`previous_schema_version`).
6. **Start the web service again**, then run the checks below.

### Data written after the backup

A restore undoes every change made between the backup and the restore.
Before restoring, compare the backup you'll restore with the fresh backup from
step 2, table by table (cases, subjects, links, agencies, users, follows,
comments):

- **Added or edited:** ids present only in the fresh backup, and ids present
  in both backups whose stored values differ. The restore undoes these
  changes. Compare the values, not only `updated_at`: some tasks change a row
  without touching it (for example `users:confirm_all` sets `confirmed_at`
  through `update_all`).
- **Deleted:** ids in the old backup that are missing from the fresh one. The
  restore brings them back, including rows that were deleted along with a case
  (its subjects, links, comments and follows). Timestamps can't show these;
  only comparing ids between the two backups does.

Put both lists in the ticket. Re-entering those changes is a manual step, and someone has to decide
whether each one is worth redoing. Keep the window short: the gate already
refuses backups older than an hour before a migration.

## Verifying an app rollback

An app rollback leaves the database alone, so the schema and data should be
exactly as they were just before the rollback, including any added-only
migrations and any writes made after the deploy. The verifier, not the
executor, runs these and pastes the results in the ticket:

1. The live Railway deployment of the `ebwiki` service is the rollback target
   (same image or commit as the deployment chosen in step 1 of "App
   rollback"). Healthy pages alone don't prove the image switched.
2. `/up` returns 200.
3. Signed in through the staging login: the home page, one case page, search
   for a known name, and the map page each load without an error.
4. `rails db:migrate:status` shows the same `up` migrations as before the
   rollback (none were rolled back).
5. Row counts for cases, users, subjects, agencies and links are the same as
   just before the rollback, give or take edits made since.

## Verifying a data recovery

The verifier, not the executor, runs these and pastes the results in the
ticket:

1. `/up` returns 200.
2. Signed in through the staging login: the home page, one case page, search
   for a known name, and the map page each load without an error.
3. `rails db:migrate:status` on the restored database matches the restored
   receipt's `previous_schema_version` as the newest `up` migration.
4. Row counts for cases, users, subjects, agencies and links match the backup.
   (`data:counts` and `data:compare` from EBWiki #4628 do this once it merges;
   until then, count with `SELECT COUNT(*)` on those tables.)
5. One recently edited case shows the edit you expect from the backup's time.

## Record for each rollback

Post this in the deploy's Linear ticket:

- Trigger, and the time it was noticed
- Kind (app rollback or data recovery), executor and verifier
- Snapshot restored (object key and receipt), if any
- Time from the decision to roll back until the verifier's checks passed
- Changes lost after the backup, and what was done about them
- The verifier's check results

## Limits not yet measured

The restore rehearsal (GKT-462, Done-when bullet 2) hasn't run, so this
protocol has **no measured recovery time and no measured data-loss window**.
Don't quote either until the rehearsal records them. The rehearsal needs
Mark's approval for the source, the destination and the operation, and Railway
SSH access (GKT-1471).
