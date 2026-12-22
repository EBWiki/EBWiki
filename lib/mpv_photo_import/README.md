# Mapping Police Violence photo import

Link-only case photos from Mapping Police Violence (MPV) CSV exports. The importer stores URLs and credit text on `cases`; it never downloads or caches image bytes.

## Matching

- **Auto-accept:** normalized victim name, date of death, and state all match an EBWiki case exactly.
- **Review queue:** same date and state with a near name match, or two of three exact fields with the third off. Rows land in `case_mpv_photo_reviews` for staff confirmation.
- **Ambiguous:** when two or more cases match exactly, each one gets a review row and none is updated.
- **Rejected:** mugshot or booking-site URLs (same host and text rules as `PhotoFinder::MugshotFilter` on the case-photo-finder branch).

## What an import never overwrites

- A photo a person set to `hidden` or `removed` stays as it is.
- A case that already shows a different photo keeps it; the new photo goes to the review queue.
- A row that creates a new `case_mpv_photo_reviews` entry counts as `review_queue`.
- A rerun that finds that review already stored for the same case and image adds nothing. That rerun counts as `kept`, whatever the existing row's status.

Washington Post sources are out of scope for this importer.

## Usage

```ruby
report = MpvPhotoImport::Importer.new(csv_path: '/path/to/mpv.csv').call
report.to_h
# => { auto_matched:, review_queue:, rejected:, skipped:, kept:, error_count: }
```

Both entry points run only when `Rails.env` is `staging` (`MpvPhotoImport::EnvironmentGuard`). Production, development, test and any other environment are refused: the rake task aborts before it reads `CSV_PATH`, and `Importer#call` checks `Rails.env` each time it runs and raises before it reads the CSV. A direct production call raises plain `RuntimeError` with the original denial message; direct calls in other denied environments raise `MpvPhotoImport::EnvironmentGuard::EnvironmentNotAllowedError`. Callers can't pass a different environment. The Railway staging image sets `RAILS_ENV=staging` (`Dockerfile.railway`).

The guard checks the Rails environment name, not the database the app is connected to. `RAILS_ENV=staging` with a `DATABASE_URL` that points at another database would still pass, so the guard alone doesn't prove the writes land in the staging database. Before a run:

1. Confirm the target database separately, for example `bin/rails runner 'puts ActiveRecord::Base.connection_db_config.configuration_hash.slice(:host, :database)'`, and check that the host and database name are staging's.
2. Rehearse the write path on a throwaway database first (a fresh local or CI database loaded with `db:schema:load`, run with `RAILS_ENV=staging`), not on a shared one.

Rake task (staging):

```bash
bin/rails mpv_photo_import:run CSV_PATH=/path/to/mpv.csv
```

The rake task exits non-zero when any row fails. Errors are logged and sent through `ErrorReporter` (Sentry when loaded, otherwise Rollbar).
