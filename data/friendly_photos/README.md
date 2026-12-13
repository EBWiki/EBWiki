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
  It also checks each picked image's shape, read from the address
  (`resize=600,180`, `width=1280&height=720`) or from the file's first bytes.
  A strip wider than 5:2 or taller than 2:5, or anything under 64 pixels on a
  side, is a logo or an ad and is skipped (`logo_or_banner_shape` in the
  summary). A wide news picture (3:2 or wider) whose caption names the person
  is marked unsure, because it's usually the place or the scene. Memorial
  cards stay sure at any shape.

## Contact sheets (visual proof)

`proof/` holds one PNG per group, showing each photo the reports picked beside the person's name, case, place, source and how sure the match is:

- `news_sure.png`: news and memorial photos with a sure match
- `news_check.png`: news and memorial photos to check
- `free_check.png`: free-license photos to check
- `review_only.png`: people whose only photo is a booking photo or a scene or police camera still. They are named, but the photo is never drawn.

`proof/summary.json` counts, for each group, how many photos loaded and why the others didn't (for example `http_403` when a site refuses the download).

The **Friendly photo proof** workflow builds them with `bin/friendly_photos_proof` and headless Chrome after each report run, when the proof code changes, or by hand. To rebuild them yourself somewhere with Chrome and web access:

```
bin/friendly_photos_proof --news data/friendly_photos/news_photos.csv \
  --images data/friendly_photos/people_images.csv \
  --work tmp/friendly_photos_proof --out data/friendly_photos/proof
```

Or run it in GitHub Actions: `gh workflow run friendly-photos-proof.yml --ref claude/gkt-1404-people-image-report`

The sheets show small copies of copyrighted photos for review. None of them may go on a case page until its owner gives permission or it passes a fair-use call.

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

## One size for every photo

A case page shows its photo as a 250 x 250 pixel square cut from the middle
of the upload. The contact sheets draw every proposed photo that way, with
its original size underneath, and mark in red any photo with a side under
250 pixels, because it would be blurred when blown up to fill the square.
`summary.json` counts those as `too_small`, and `news_photos.csv` has
`image_size` and `fits_case_photo` (yes, no, or unknown when the size could
not be read). EBWiki itself now refuses an uploaded photo smaller than
250 x 250; see `docs/use-cases/case-photos.md`.
