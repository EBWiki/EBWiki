# EBWiki Rails staging on Railway

This document describes how the **Rails** EBWiki archive deploys to Railway from
`main`, and which environment variable **names** belong in Doppler config
`ebwiki/stg` (values live only in Doppler and Railway. Do not commit them).

The Hanami photo-search preview is not on `main`. The same files are on the
[`feature/hanami`](https://github.com/EBWiki/EBWiki/tree/feature/hanami) branch.
The larger Hanami rewrite stays on the existing cutover drafts
[#4413](https://github.com/EBWiki/EBWiki/pull/4413) and
[#4419](https://github.com/EBWiki/EBWiki/pull/4419).

Linear: [GKT-460](https://linear.app/gkt/issue/GKT-460).

## Deploy path

1. Merge-ready changes land on GitHub `main`.
2. Railway watches `main` on `EBWiki/EBWiki` and builds with
   **`Dockerfile.railway`**. Staging's build and deploy settings are also defined
   outside `railway.toml` (see [Where Railway settings live](#where-railway-settings-live)).
3. **Pre-deploy:** `bash release-tasks.sh` (with `set -euo pipefail`), which runs
   **`bundle exec rails db:migrate` only**. It does **not** run `db:seed`,
   `db:reset`, `db:setup`, or `db:schema:load`. It does **not** load
   `db/seeds.rb` (seeds are limited to development and test) and does **not**
   create tables on an empty database. Failed migrations exit nonzero before the
   new image is considered healthy (platform-dependent).
4. **Start:** `bundle exec puma -C config/puma.rb`.

**Static assets:** Staging serves precompiled files from `/assets` on the same
host as the app (`config/environments/staging.rb` uses optional `ASSET_HOST` only
when set). Do not point staging HTML at legacy CloudFront URLs unless that CDN
serves the same digests as the current container build.
5. **Liveness (Railway deploy health check):** HTTP `GET /up` — fast “app booted”
   probe only (`railway.toml` `healthcheckPath`). Returns **200** when Rails is
   up; **503** if the liveness handler errors. JSON may include `deploy_rev`.
6. **Readiness (operators):** HTTP `GET /health` — checks Postgres (`SELECT 1`)
   and Redis (`PING` via `REDIS_URL`). Each check uses a ~2s timeout.
   JSON shape: `{ "status", "checks": { "postgres"|"redis":
   { "status", "latency_ms" } }, "deploy_rev" }`. Returns **200** when all pass,
   **503** when any fail. Responses never include error messages or secrets.
7. **Revision in HTML:** Every page includes `<!-- deploy_rev: … -->` in the
   footer when `DEPLOY_REV` or `RAILWAY_GIT_COMMIT_SHA` is set (same SHA as
   `/up` and `/health`).

The root **`Dockerfile`** is unchanged for the Docker Hub workflow
(`.github/workflows/publish_docker_image.yml`). Only Railway uses
`Dockerfile.railway`.

Database config is **not** committed: the image copies
`config/database.railway.yml` to `config/database.yml` at build time so staging
boots from **`DATABASE_URL`** only. The image installs **PostgreSQL client 17**
(PGDG) so `pg_dump` matches Postgres 17 features in `db/structure.sql` (for
example `SET transaction_timeout`).

## Where Railway settings live

Railway stops reading `railway.toml` for legacy services on 2027-01-01
(Railway docs, Config as Code: `https://docs.railway.com/config-as-code`). From that
date, editing `railway.toml` has no effect.

- **`ebwiki` (staging):** change settings in
  [`.railway/railway.ts`](../.railway/railway.ts) and apply them as described in
  [`.railway/README.md`](../.railway/README.md). A later apply can overwrite a
  change made only in the Railway dashboard.
- **`ebwiki-web` and `ebwiki-maps` (review):** their settings are saved on each
  service in the Railway project `ebwiki-friendly-photos-review`. Change them
  there.

Saved settings, read from Railway on 2026-12-30:

| Setting | `ebwiki` (staging) | `ebwiki-web` (review) | `ebwiki-maps` (review) |
| --- | --- | --- | --- |
| Dockerfile | `Dockerfile.railway` | `Dockerfile.review` | `Dockerfile.review` |
| Start | `bundle exec puma -C config/puma.rb`, through Doppler | `bundle exec puma -C config/puma.rb` | `bundle exec puma -C config/puma.rb` |
| Pre-deploy | `bash release-tasks.sh`, through Doppler | `bash release-tasks.sh` | `echo skip-migrate` |
| Health check | `/up` | none | `/up` |

"Through Doppler" means the command starts with
`doppler run --project ebwiki --config stg --`. While Railway still reads
`railway.toml`, its values take priority over the saved ones, including commands
without that prefix.

**Do not merge `main` into the two review branches before 2027-01-01.** Those
branches have no `railway.toml` today. If a review service reads the one from
`main`, it can build the staging image, and `ebwiki-maps` can start running
migrations. From 2027-01-01 Railway ignores the file and the saved settings
apply.

## Hanami preview is not on main

This Railway service is the Rails archive. It builds `Dockerfile.railway` from
`main` and serves staging.ebwiki.org. `apps/hanami` is not on `main`.

The photo-search preview, including `apps/hanami`, the plan, screenshots, and
spike scripts, is on
[`feature/hanami`](https://github.com/EBWiki/EBWiki/tree/feature/hanami). If the
separate `ebwiki-hanami-staging` service (hanami.ebwiki.org) builds
`apps/hanami/Dockerfile`, point that service at `feature/hanami`.

The larger Hanami rewrite is still the open draft pull requests
[#4413](https://github.com/EBWiki/EBWiki/pull/4413) and
[#4419](https://github.com/EBWiki/EBWiki/pull/4419). Those drafts are not on
`main`.

The Rails service and any Hanami service stay separate. They can use the same
style of `DATABASE_URL`, but they are not the same codebase and not the same
Railway service.

## Database on a new Postgres instance

Each deploy runs **`db:migrate`** against the service’s `DATABASE_URL`. If the
database is **empty** (no tables yet), migrate has nothing to apply and the app
will not boot until a schema exists.

**One-time setup** (pick one, as an operator with access to the Railway service
shell or a local `DATABASE_URL` pointing at that database):

- Load the committed schema: `bundle exec rails db:schema:load`
- Or restore from a Postgres dump taken from another EBWiki environment

After that, normal deploys only need `db:migrate`. Do not run `db:seed` or
`db:setup` on staging: `db/seeds.rb` uses FactoryBot and demo users and is
restricted to development and test.

## Reset a staging admin password

Staging does not run seeds, so there is often no working admin login after
`db:schema:load` or a restore. Use the Rails task below from a Railway shell on
the staging service. It generates a new password, saves it on the admin user,
and stores the login in Doppler. The password is never printed in the shell.

1. Open the Railway staging service and run `railway ssh` (or the equivalent
   shell for that service).
2. Ensure `DOPPLER_STG_ACCOUNTS_TOKEN` is set on the service. The task also
   reads optional `DOPPLER_ACCOUNTS_PROJECT` (default `ebwiki`) and
   `DOPPLER_ACCOUNTS_CONFIG` (default `stg_accounts`).
3. The task runs only when `RAILS_ENV=staging`, or when `ALLOW_ADMIN_PASSWORD_RESET=1`
   is set in development or test (for example specs or a local console). Production
   always refuses, even if `ALLOW_ADMIN_PASSWORD_RESET=1` is set.
4. Run:

   ```bash
   bin/rails "users:reset_admin_password[admin@example.org]"
   ```

   Replace the email with an existing user whose `admin` flag is true.

5. Retrieve the login from Doppler project `ebwiki`, config `stg_accounts`
   (unless overridden by the env vars above): secrets `STAGING_ADMIN_EMAIL`
   and `STAGING_ADMIN_PASSWORD`.

On success the task prints one line naming the Doppler project and config. It
exits with a nonzero status if the user is missing, is not an admin, the token
is unset, or Doppler rejects the upload.

## Rollback

**Redeploy an older build in Railway:** open the service → **Deployments** →
select a previous successful deployment → **Redeploy**. That rolls the **running
code and container image** back; it does **not** reverse migrations.

**Migrations are forward-only.** Rolling code back leaves the database at the
newer schema version. Options:

- **Fix forward:** ship a new commit on `main` that corrects the problem and
  migrate again.
- **Manual down (rare):** run `rails db:migrate:down` (or a targeted rollback)
  from a one-off shell against staging only when you know the exact migration to
  reverse and accept the data risk.
- **Restore the database from a snapshot:** follow "Restore from R2 (inside
  Railway)" in [`infra/staging/MIGRATIONS_ROLLBACK.md`](../infra/staging/MIGRATIONS_ROLLBACK.md).
  The restore replaces the staging data and needs `railway ssh` on the Postgres
  service. Get Mark's OK before running it.

**Confirm what is live:** `GET /up` and `GET /health` with `Accept:
application/json`. Check `deploy_rev` (from `DEPLOY_REV` or
`RAILWAY_GIT_COMMIT_SHA`) matches the deployment you expect. View page source
for `<!-- deploy_rev: … -->` in the footer when browsing the site.

## Doppler mapping (`ebwiki/stg`)

Set each name below in Railway (or sync from Doppler `ebwiki/stg`). Names match
1:1 unless noted. For local development, the same names (with comments on
required vs optional) are grouped in `.env.example`.

### Core runtime

| Variable | Purpose |
| --- | --- |
| `RAILS_ENV` | Must be `staging` for this service |
| `RACK_ENV` | Same as `RAILS_ENV` |
| `SECRET_KEY_BASE` | Rails signed cookies / secrets |
| `DATABASE_URL` | Postgres (sole DB config at runtime) |
| `REDIS_URL` | Cache / Action Cable (see `config/environments/staging.rb`) |
| `PORT` | Injected by Railway; Puma binds via `config/puma.rb` |
| `HOST` | Custom public hostname allowed in staging host authorization (with Railway’s domain; see below) |

### Deploy visibility

| Variable | Purpose |
| --- | --- |
| `DEPLOY_REV` | Optional explicit git SHA for `/up` and footer |
| `RAILWAY_GIT_COMMIT_SHA` | Auto-set by Railway when deploying from GitHub |

### AWS / uploads

| Variable | Purpose |
| --- | --- |
| `AWS_ACCESS_KEY_ID` | S3 / CarrierWave (optional on staging: file storage when unset) |
| `AWS_SECRET_KEY_ID` | S3 secret (note `_KEY_ID` suffix in this app) |
| `S3_BUCKET` | Upload bucket |
| `FOG_DIRECTORY` | Sitemap / Fog directory name |

### Mail / marketing

| Variable | Purpose |
| --- | --- |
| `MAILCHIMP_API_KEY` | Mailchimp API |
| `MAILCHIMP_LIST_ID` | List for subscriptions |
| `MAILCHIMP_LINK` | Newsletter signup link in header |

### Analytics / maps

| Variable | Purpose |
| --- | --- |
| `GOOGLE_ANALYTICS_MEASUREMENT_ID` | gtag.js in layout |
| `GOOGLE_TAG_MANAGER_ID` | GTM noscript iframe |
| `GOOGLE_MAPS_API_KEY` | Geocoder |

### Observability / misc

| Variable | Purpose |
| --- | --- |
| `ROLLBAR_ACCESS_TOKEN` | Error reporting, including photo finder lookup failures. Without it the tracker stays off and reports nothing |
| `ROLLBAR_ENV` | Rollbar environment label (falls back to the Rails env) |
| `ROLLBAR_DEPLOY_TRACKING` | Set to `false` to stop boots from recording a deploy in Rollbar |
| `DEPLOY_USER` | Deployer name shown in Rollbar (defaults to `railway`) |
| `EBWIKI_SITEMAP_URL` | Sitemap URL reference |
| `RECAPTCHA_SITE_KEY` | reCAPTCHA site key (if enabled) |
| `RECAPTCHA_SECRET_KEY` | reCAPTCHA secret |

Each boot writes two log lines. `error_tracker=rollbar enabled=… rev=…` states
whether reports can be sent and for which commit, and `connections db=… redis=…
s3=… smtp=…` lists the outside services the process is wired to. Both are safe
to keep in logs: they name hosts and on/off flags, never credentials. When a
crash needs explaining, read the last pair of lines before it.

### Railway-injected (read-only)

Railway adds names such as `RAILWAY_ENVIRONMENT`, `RAILWAY_PUBLIC_DOMAIN`,
`RAILWAY_SERVICE_*`, and related `RAILWAY_*` variables. Do not duplicate them in
Doppler unless you intentionally override; they are not part of `ebwiki/stg`.

**Host authorization on staging** (`config/initializers/staging_railway_hosts.rb`)
allows only `HOST` (when set) and `RAILWAY_PUBLIC_DOMAIN` (Railway’s default
service URL host). It does not allow every `*.railway.app` subdomain. When neither
variable is set, every host is denied except `GET /up` (Rails treats an empty
allow-list as “permit all,” so staging installs a deny-all sentinel instead).
Railway’s deploy health check hits `GET /up`, which is excluded from host
authorization so liveness probes succeed before a custom domain is attached.

## Operator checklist

- [ ] Railway service: repo `EBWiki/EBWiki`, branch `main`, Dockerfile path
  `Dockerfile.railway`.
- [ ] Variables synced from Doppler `ebwiki/stg` (names above).
- [ ] Health check path `/up` returns **200**.
- [ ] After deploy, `curl -sS -H 'Accept: application/json' https://<host>/up`
  shows `deploy_rev` matching the deployed `main` commit.

## Photo candidates for cases with no photo

To get a review list of web photo candidates for cases that have no photo, run
this in the Railway service shell:

```sh
bin/rails "friendly_photos:review_list[10]"
```

Set `HOST` or `RAILWAY_PUBLIC_DOMAIN` to the site hostname before running the
task so the report can link to the photo finder.

It takes cases with no uploaded or reviewed photo in case ID order (1 to 50,
default 10), searches Wikipedia, Wikimedia Commons and Openverse for each, and
prints Markdown with source and rights links when available. Likely
booking photos are marked "FLAGGED". Rails blocks writes through Active Record
while building the list. The report leaves photos unattached. A person applies
a photo from the case's photo page after checking it.

A picture is listed only when the person's first and last name appear close
together in its title, the last part of its page address or its file name. A
page without the name there, such as an election page, is left out. A case whose name is a single word
is not searched, and the list says so. The case's photo page uses the same rule.
A different person with the same name can still be listed, and so can a team or
building named after the person.

Each photo is marked. "name, place and year match" means the words of the result
name the person and also give the case's city or state and the year of the case
date. "name only, not confirmed" means they do not. Check both kinds before using
a photo. See "Photo finder place and year matching" in
[DEVELOPMENT.md](../DEVELOPMENT.md).

When Wikimedia Commons says it is busy, the search tries twice more after short
waits. If a source still fails, the list names the case and the source near the
top and does not call that case "none found". Run the list again for those
cases. The case's photo page does not show which source failed.
