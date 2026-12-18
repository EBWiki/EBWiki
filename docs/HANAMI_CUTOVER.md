# Hanami cutover

The public site is still the Rails application. This branch adds a second app in `apps/hanami` that reads cases, search, and the map from Postgres. Visitors of ebwiki.org stay on Rails. Nothing in the Rails routes, models, or Railway start command changes.

The preview is the restart of the earlier Hanami work. It is built from current `main` as its own branch. The older pull requests are left open and unchanged so a reviewer can close them after this one is accepted.

## What the preview does

- Lists cases and opens one case by its public slug.
- Searches the same weighted text column Rails already stores on `cases.tsv`.
- Shows cases that have coordinates, as a list and as a map.
- Answers `GET /up` when the process is serving, and `GET /health` when Postgres answers. The health JSON has a status and a latency. It does not include error text.
- Writes one JSON line per request. The line has the method, path, status, and duration. It does not include the query string, so a search for a person's name is not written to the log. The process logger hides the same text, including the SQL it would otherwise print.
- Reports exceptions to Sentry only when `SENTRY_DSN` is set. Personal data is turned off. With no key, the reporter does nothing.
- Refuses to create or drop tables unless the database is the local preview database `ebwiki_hanami` or `ebwiki_hanami_test`.

The preview has no form that writes a case, comment, follow, or user.

## How to run it

See `apps/hanami/README.md`. A separate Railway service can build `apps/hanami/Dockerfile`. Do not point the existing Rails service at that Dockerfile.

## How it was checked

From `apps/hanami`:

- `bundle exec standardrb`
- `bundle exec bundler-audit check --update`
- `bundle exec rspec`

The Rails test suite was not run. This change does not edit Rails application code.

## Rollback

Revert this branch. The Rails site does not read the preview app, so reverting it does not change ebwiki.org. If a separate Hanami service was deployed, stop that service or point it back at the previous image. No migration runs against the shared database.

## What is left

These are the pieces the older pull requests were carrying. They are not in this preview:

- Shared sign-in with the Rails session, registration, password reset, and account confirmation.
- Creating and editing cases, comments, and follows.
- Mail when a case changes, including mail to followers. Mail stays off.
- Photo review, refusing mugshots, source rules, and the homonym check.
- Staff pages for users and comments.
- Editing history and reverting a case.
- Agencies and organizations as their own pages.
- A production cutover (DNS, process manager, then removing Rails).
- Fetching a session secret from Doppler in CI. That returns when sign-in exists. This suite uses a local database and does not need that secret.
- The photo-search preview that was moved to `feature/hanami` in pull request 4605. That branch is separate. Do not treat this preview as that photo finder.

## Older pull requests this replaces

Close these after review. This branch does not close them.

- [#4419](https://github.com/EBWiki/EBWiki/pull/4419) Hanami cutover for maps, photos, and Doppler CI
- [#4413](https://github.com/EBWiki/EBWiki/pull/4413) Long-running Hanami branch until cutover
- [#4557](https://github.com/EBWiki/EBWiki/pull/4557) Mail, shared login, and avatar writes
- [#4558](https://github.com/EBWiki/EBWiki/pull/4558) Notify followers when a case is updated
- [#4573](https://github.com/EBWiki/EBWiki/pull/4573) Follower lookup and the pending delete-mail example
- [#4574](https://github.com/EBWiki/EBWiki/pull/4574) Upgrade crass on the old Hanami lockfile
- [#4512](https://github.com/EBWiki/EBWiki/pull/4512) Refuse mugshots as case photos
- [#4514](https://github.com/EBWiki/EBWiki/pull/4514) Tests that the new site refuses mugshots
- [#4515](https://github.com/EBWiki/EBWiki/pull/4515) Keep the case summary when a photo is added
- [#4576](https://github.com/EBWiki/EBWiki/pull/4576) Rights link on each photo candidate
- [#4463](https://github.com/EBWiki/EBWiki/pull/4463) Source policy helpers
- [#4464](https://github.com/EBWiki/EBWiki/pull/4464) Mugshot classifier
- [#4465](https://github.com/EBWiki/EBWiki/pull/4465) Homonym detector
- [#4466](https://github.com/EBWiki/EBWiki/pull/4466) Gate search hits with the source policy
- [#4467](https://github.com/EBWiki/EBWiki/pull/4467) Search clients
- [#4468](https://github.com/EBWiki/EBWiki/pull/4468) Homonym detector on the source-policy stack
- [#4470](https://github.com/EBWiki/EBWiki/pull/4470) Mugshot classifier on the source-policy stack
- [#4472](https://github.com/EBWiki/EBWiki/pull/4472) Integrated photo search stack
