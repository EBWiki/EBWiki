# Friendly photo report data

`cases_repo_dump_2020.log` lists every case and person in `latest.dump`, the
production backup committed in 3abd890321 (September 2020) and removed from the
repo in 4acb30c552. Only the `cases`, `subjects` and `states` tables were read.
Each line is a `FriendlyPhotos::CaseExport` record.

The **Friendly photo report** workflow runs `bin/friendly_photos_image_report`
on that file and commits `people_images.csv` and `people_images_summary.json`
here. Nothing is written to any database.

## Rebuild the export

```sh
pg_restore -s latest.dump | psql "$LOCAL_DB"
pg_restore -a -t cases -t subjects -t states latest.dump | psql "$LOCAL_DB"
```

Then export each case as JSON (`case_id`, `slug`, `title`, `city`,
`state_name`, `date`, `avatar`, `default_avatar_url`, `subject_names`) and wrap
each one with `FriendlyPhotos::CaseExport.line`.
