# Copy existing case photos to Active Storage

Deploy this change first. Case pages and editors continue to use the current photo system while the copies are prepared.

1. In staging, confirm that Active Storage uses the intended persistent S3 bucket and can write to it. Check the stage's bucket and credentials before running the job.
2. Run `DRY_RUN=1 bin/rails active_storage:backfill_case_photos` to check the legacy source. Run `bin/rails active_storage:backfill_case_photos` to copy the files. Resolve missing source files and errors.
3. Run `bin/rails active_storage:verify_case_photo_copies`. It reads both stored files and checks that their bytes match. It exits with an error for unreadable, missing, or different copies and flags cases that only have a legacy photo URL. Review those cases individually. The task logs the case IDs for follow-up without fetching external URLs.
4. Rehearse the switch in staging. Before switching an environment, pause legacy photo writes and repeat the copy and verification while writes are paused. An older successful run cannot account for later photo edits. Keep the legacy photo data available for rollback.
5. Production copy, switch, and database cleanup each need Mark's approval. Schedule the separate database cleanup after the switch has been stable for two weeks. Confirm a restorable backup and resolve any outstanding photo checks before dropping the legacy fields.
