# Data counts

Two rake tasks check that two copies of EBWiki's data hold the same number of
rows. Use them before and after any copy, restore or switch, for example when
the Railway staging database is copied to production, or when a Hanami copy is
taken from the Rails database.

Both tasks only read. `data:counts` runs one `SELECT COUNT(*)` per metric and
nothing else. `data:compare` reads two JSON files and touches no database.

## Metrics

| Metric | What it counts |
| --- | --- |
| `cases` | every case |
| `users` | every user |
| `confirmed_users` | users with `confirmed_at` set |
| `follows` | every follow |
| `case_follows` | follows of a case |
| `versions` | every edit history row |
| `case_versions` | edit history rows for cases |

The list lives in `DataCounts::METRICS` (`lib/data_counts.rb`). A metric that
exists on only one side counts as a mismatch.

## Take the counts

Run against the database in `DATABASE_URL`:

```sh
bin/rails data:counts OUT=tmp/counts-rails.json
```

To count another copy, run the same task with that copy's `DATABASE_URL`:

```sh
DATABASE_URL=<copy url> bin/rails data:counts OUT=tmp/counts-copy.json
```

On Railway, run it in the service shell (`railway ssh`) so the URL never leaves
the service. Don't paste database URLs into tickets or chat.

## Compare

```sh
bin/rails data:compare LEFT=tmp/counts-rails.json RIGHT=tmp/counts-copy.json
```

It prints one line per metric. It exits 0 and prints `All counts match.` when
every count is equal, and exits 1 with `Counts differ.` otherwise.

## Manual test

1. On a local database with seed data, run `bin/rails data:counts OUT=tmp/a.json`.
2. Copy the file to `tmp/b.json` and run the compare. It prints `All counts match.`
3. Edit one number in `tmp/b.json` and compare again. That line shows `MISMATCH`
   and the task exits 1.
