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
- `ambiguous`: the name matches but the date or state differs, several cases match,
  the case title names the person but the case's subjects name someone else, the only
  match is a case dated before 2020-01-01, or a case on the same date, city and state
  has a different name. A person decides.
- `invalid`: a required field is missing or malformed, the date is outside the window,
  or the row repeats an earlier row (same name and date). `reason` says which.
- `missing`: no case with this name, and no case on the same date and place.

Names are compared after removing case, accents, punctuation, hyphens and the
suffixes Jr, Sr, II, III and IV. Letters from any script are kept, so names written
in other scripts stay distinct; a name with no letters or digits is `invalid`.

## Step 2: review

Open `report.csv` as plain text, or import it into a spreadsheet with every column set
to text. The source data comes from outside EBWiki, so don't let a spreadsheet run any
of it as a formula. As a second guard, the report writes any cell that starts with
`=`, `+`, `-` or `@` with a leading apostrophe, and such rows are marked `invalid`.

For each row that should become a case, type `import` in the
`review` column. Leave everything else blank. Only rows whose report status is `missing` can
be imported; the importer skips any other row even if it is marked.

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
records report (GKT-2152), run <RUN_ID>". Existing cases, subjects and links are never updated.
All rows are saved in one transaction: if any row fails, nothing is saved.

Saving a case geocodes its city and state through the app's normal geocoder.

## Before a live import

1. Confirm which database `DATABASE_URL` points at (staging reads it from Doppler
   config `stg`, not from Railway's own Postgres).
2. Take a verified backup of that database.
3. Rehearse steps 1 to 3 against a disposable copy, and check the counts.
4. Get the human approval the ticket names before running with `CONFIRM=import`.

## Rollback

Each confirmed import has a run ID (a UTC timestamp plus a random suffix), printed as
"Import committed. Run <RUN_ID>." along with the created case IDs. The import also
writes those IDs to `<report>.run-<RUN_ID>.created.txt`. Keep that file with the
approval record. If the file can't be written, the import stays committed and the
task prints a warning; the printed IDs are then the record.

If the run ID was lost (the terminal closed, say), list every run and its case count:

```sh
bin/rails shooting_records:runs
```

To see what one run created, read only:

```sh
bin/rails "shooting_records:rollback_plan[RUN_ID]"
```

It lists only cases whose creation carries that run's edit summary and had no
signed-in user behind it, so earlier runs and cases people created by hand are left
out. Check its list against the `.created.txt` file. It sorts the cases into two
groups:

- **Untouched since import**: no later edits (including a summary-only save), no
  changed, added or removed subject or link, no agency, comment or follower. A change
  counts however soon after the import it happened: the plan compares each row's
  Postgres transaction ID with the import's. With the
  same approval as the import, delete these with the guarded task below, never with a
  hand-typed `destroy`.
- **Needs a decision**: the case gained edits, comments or followers after the
  import. Deleting it would also delete that later work, and a backup taken before
  the import doesn't hold it. Don't delete these; a person decides case by case
  whether to correct the case instead.

The plan itself deletes nothing. To delete, pass the run file as the list of cases
you approved (dry run first):

```sh
bin/rails "shooting_records:delete_untouched[RUN_ID,report.csv.run-RUN_ID.created.txt]"
CONFIRM=delete bin/rails "shooting_records:delete_untouched[RUN_ID,report.csv.run-RUN_ID.created.txt]"
```

It locks the run's cases and blocks new comments, followers, subjects, links and
agencies for the few seconds it runs, checks every case again, and deletes only cases
that are still untouched and listed in the run file. Anything else is refused and
listed. That way a comment someone adds after you read the plan is never deleted.
If the run file was never written, put the case IDs the import printed into a file, one
per line, and pass that instead.

Restoring the pre-import backup is the full rollback only while no case has gained
later work.

## Concurrent changes

The importer holds a Postgres advisory lock for its whole transaction, so two
imports can't check and insert at the same time. It can't stop a person from
adding the same case through the website during the few seconds an import runs.
Run the import when no one is entering cases, and run the comparison again after it
to catch a duplicate.

## Manual test

1. On a development database with at least one case, write a two-row `input.csv`:
   one row copying an existing case's subject name, date, city and state, and one
   invented person dated yesterday.
2. Run step 1. Expect `existing: 1` and `missing: 1`.
3. Mark the missing row `import` and run step 3 without `CONFIRM`. Expect "Dry run"
   and no new case.
4. Run it with `CONFIRM=import`. Expect "created", then find the case by name.
5. Run it again with `CONFIRM=import`. Expect "skipped" and no second case.
