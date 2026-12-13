# Shooting records: compare and import

Two Rake tasks check a list of police shootings from 2020-01-01 to today against
EBWiki, and add the people who are missing after a person has reviewed them.
Code: `lib/shooting_records/`. Ticket: GKT-2152.

## Input file

A UTF-8 CSV with this header row. Column order doesn't matter; names are case-insensitive.

| Column | Required | Format |
| --- | --- | --- |
| `name` | yes | the person's full name |
| `date` | yes | `YYYY-MM-DD`, from 2020-01-01 through today |
| `city` | yes | city name |
| `state` | yes | two-letter state code, such as `OH` |
| `age` | no | whole number |
| `source_url` | yes | `http` or `https` address of the source |
| `source_title` | no | title shown for the source link |

Convert whatever data source is used into this shape first. Record which source and
which download date the file came from in the ticket.

## Step 1: compare (read only)

```sh
bin/rails "shooting_records:compare[input.csv,report.csv]"
```

The comparison runs inside `while_preventing_writes`, so it cannot change the
database. Each input row gets a `status`:

- `existing`: exactly one case has a subject (or a title) with the same name, a date
  within 7 days and the same state. `case_ids` names it.
- `ambiguous`: the name matches but the date or state differs, several cases match, or
  a case on the same date, city and state has a different name. A person decides.
- `invalid`: a required field is missing or malformed, the date is outside the window,
  or the row repeats an earlier row (same name and date). `reason` says which.
- `missing`: no case with this name, and no case on the same date and place.

Names are compared after removing case, accents, punctuation, hyphens and the
suffixes Jr, Sr, II, III and IV.

## Step 2: review

Open `report.csv`. For each row that should become a case, type `import` in the
`review` column. Leave everything else blank. Only `missing` rows can be imported;
the importer skips any other row even if it is marked.

## Step 3: import (dry run first)

```sh
bin/rails "shooting_records:import[report.csv]"                  # dry run, saves nothing
CONFIRM=import bin/rails "shooting_records:import[report.csv]"   # writes
```

For each marked row the importer checks the database again. It creates a case only
if the row is still `missing`, so a second run of the same report creates nothing.
Each new case gets one subject (name and age), one link (`source_url`,
`source_title`), cause of death `shooting`, and a short overview and blurb built
from the row. The edit history comment reads "Imported from a reviewed shooting
records report (GKT-2152)". Existing cases, subjects and links are never updated.
All rows are saved in one transaction: if any row fails, nothing is saved.

Saving a case geocodes its city and state through the app's normal geocoder.

## Before a live import

1. Confirm which database `DATABASE_URL` points at (staging reads it from Doppler
   config `stg`, not from Railway's own Postgres).
2. Take a verified backup of that database.
3. Rehearse steps 1 to 3 against a disposable copy, and check the counts.
4. Get the human approval the ticket names before running with `CONFIRM=import`.

## Rollback

New cases can be found by their edit history comment:

```ruby
ids = PaperTrail::Version.where(item_type: 'Case', event: 'create',
  comment: ShootingRecords::Importer::EDIT_SUMMARY).pluck(:item_id)
Case.where(id: ids).find_each(&:destroy)  # subjects and links go with them
```

Deleting live records needs the same approval as the import. Restoring the backup
from "Before a live import" is the full rollback.

## Manual test

1. On a development database with at least one case, write a two-row `input.csv`:
   one row copying an existing case's subject name, date, city and state, and one
   invented person dated yesterday.
2. Run step 1. Expect `existing: 1` and `missing: 1`.
3. Mark the missing row `import` and run step 3 without `CONFIRM`. Expect "Dry run"
   and no new case.
4. Run it with `CONFIRM=import`. Expect "created", then find the case by name.
5. Run it again with `CONFIRM=import`. Expect "skipped" and no second case.
