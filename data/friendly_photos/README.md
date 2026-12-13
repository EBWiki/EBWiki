# Friendly photo report data

`cases_repo_dump_2020.log` lists every case and person in `latest.dump`, the
production backup committed in 3abd890321 (September 2020) and removed from the
repo in 4acb30c552. Only the `cases`, `subjects`, `states` and `links` tables
were read. Each line is a `FriendlyPhotos::CaseExport` record, including the
case's source links (`source_urls`, in the order the case lists them).

The **Friendly photo report** workflow runs two reports on that file and
commits their output here. Nothing is written to any database.

- `bin/friendly_photos_image_report` writes `people_images.csv` and
  `people_images_summary.json`: free and open-licensed portraits from
  Wikipedia, Commons and Openverse. It runs with `--non-commercial-ok`, since
  EBWiki isn't commercial; the `use_conditions` column says what each license
  asks for (credit, no changes, same license).
- `bin/friendly_photos_news_report` writes `news_photos.csv` and
  `news_photos_summary.json`: the lead photo of the news and memorial pages
  each case links to, read from the Internet Archive when a page is gone.
  These photos are copyrighted. The `owner` and `rights` columns say who to
  ask; each one needs permission or a fair-use call before it goes on a case.
  Booking photos and possible scene or injury pictures are flagged.

## Check one person by hand

```sh
bin/friendly_photos_news_report --export repo_dump_2020=data/friendly_photos/cases_repo_dump_2020.log \
  --limit 20 --out /tmp/news.csv --summary /tmp/news.json
```

Open a `found` row's `article_url` and confirm the page is about that person
and the `image_url` shows them.

## Rebuild the export

```sh
pg_restore -s latest.dump | psql "$LOCAL_DB"
pg_restore -a -t cases -t subjects -t states -t links latest.dump | psql "$LOCAL_DB"
```

Then export each case as JSON (`case_id`, `slug`, `title`, `city`,
`state_name`, `date`, `avatar`, `default_avatar_url`, `subject_names`, and
`source_urls` from `links` where `linkable_type = 'Case'`, ordered by id) and
wrap each one with `FriendlyPhotos::CaseExport.line`.
