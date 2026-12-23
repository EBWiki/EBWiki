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
   **`Dockerfile.railway`** (see `railway.toml`).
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

## Review services

Railway reads `railway.toml` at the repo root for every service that builds
from this repo, unless the service names another file. Config in that file
overrides the dashboard. So once a review branch pulls in `main`, the root file
would switch its review service to `Dockerfile.railway` and staging's
pre-deploy command.

The review services read **`railway.review.toml`** instead:

Expected settings after opting in. Recheck the current service settings before
rollout, including each health check.

| Service | Project | Config file | Builder | Dockerfile | Start | Pre-deploy | Health check |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `ebwiki-web` | `ebwiki-friendly-photos-review` | `/railway.review.toml` | Dockerfile | `Dockerfile.review` | `bundle exec puma -C config/puma.rb` | `bash release-tasks.sh --railway-review` (migrate after opt-in) | none |
| `ebwiki-maps` | `ebwiki-friendly-photos-review` | `/railway.review.toml` | Dockerfile | `Dockerfile.review` | `bundle exec puma -C config/puma.rb` | `bash release-tasks.sh --railway-review` (skip migrations after opt-in) | `/up` |
| `ebwiki` (staging) | `ebwiki` | `/railway.toml` (default) | Dockerfile | `Dockerfile.railway` | `bundle exec puma -C config/puma.rb` | `bash release-tasks.sh` | `/up` |

For staging, `railway.toml` overrides what is saved in the dashboard, and the
two differ (read from Railway's saved settings on 2026-12-13):

| Staging setting | Effective now (from `railway.toml`) | Saved in Railway (used after 2027-01-01) |
| --- | --- | --- |
| Start | `bundle exec puma -C config/puma.rb` | `doppler run --project ebwiki --config stg -- bundle exec puma -C config/puma.rb` |
| Pre-deploy | `bash release-tasks.sh` | `doppler run --project ebwiki --config stg -- bash release-tasks.sh` (900 s timeout) |
| Restart policy | `ON_FAILURE`, 3 retries | 3 retries, no type set |
| Builder, Dockerfile, health check | Dockerfile, `Dockerfile.railway`, `/up` (300 s) | same |

When Railway stops reading the legacy file on 2027-01-01, it uses the saved
settings unless infrastructure as code supplies replacements. Before the
cutoff, verify staging in the configuration mode that will apply afterward.
Record the exact revision and deployment ID together with the effective
builder, Dockerfile, start and pre-deploy commands, timeout, restart policy and
health check. Confirm that migrations succeed against the staging database
and the deployed app passes its health check and a representative staging
flow.

If the cutover fails, restore the settings from that verified pair and redeploy
its exact revision. Verify the effective settings, migration result and app
behavior again. A prior green deploy that still used the legacy TOML does
not establish a working recovery pair for the new mode. If no working pair
has been verified, stop the rollout and resolve that gap before proceeding.

`railway.review.toml` sets `Dockerfile.review`, the Puma start command, and a
pre-deploy check. The check permits a new deployment only in the
`ebwiki-friendly-photos-review` project on `ebwiki-web` or `ebwiki-maps`, and
only when `EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=true` is set on that service.
If the flag is missing or off, Railway may build the image but stops the
deployment before the review app starts or any migrations run.

Set `EBWIKI_RUN_RELEASE_MIGRATIONS=false` as a Railway service variable for
`ebwiki-maps`. The release script also defaults to skipping migrations on that
service and rejects `true` there. In opted-in review deployments, `ebwiki-web`
runs migrations by default and an invalid value stops the release before Rails
runs. Standard staging and Heroku release commands always attempt migrations,
regardless of this variable. Railway still selects the Dockerfile and pre-deploy
command from its service settings and configuration.

Neither review branch has `railway.review.toml` yet, and neither service has a
custom config path set today. Railway says services that never used config as
code can't start using it, so check that the setting is offered for each service
before relying on it. Roll it out per service, in this order, before its branch
pulls in `main`:

1. Record and verify the saved dashboard settings before pushing to the
   watched branch. Confirm the intended builder, start command, pre-deploy
   command and health check for each service. Verify that the effective web
   command runs the intended migrations and the effective maps command skips
   them. Stop if those commands or their source cannot be verified.
   Land `railway.review.toml`,
   `Dockerfile.review`, and the updated `release-tasks.sh` on the branch the
   service deploys before it takes in the root `railway.toml`. Let the deploy
   finish under the saved settings. Record its healthy deployment and full
   commit SHA as the **fallback candidate**.
2. On the service's settings page, set the custom config file to
   `/railway.review.toml` (Railway wants the absolute path in the repo). If the
   setting isn't offered, stop: the dashboard settings stay in charge and this
   file does nothing for that service.
3. On that service only, set `EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=true` when
   ready to activate. Deploy the exact fallback candidate SHA with the custom
   config path and the flag on. Verify the active deployment's full SHA,
   health, builder, Dockerfile, start command, pre-deploy command, and health
   check against the recorded SHA and the table above. Record that successful
   deployment on the ticket as the **verified fallback**. If the candidate
   cannot be deployed and verified under those settings, stop before bringing
   in `main`. Restore dashboard settings only through the guarded handback
   procedure below. A deployment of a different SHA cannot verify this candidate.
4. Only then merge `main` into the branch.

Turning the flag off prevents subsequent deployments using the review config.
It does not stop a deployment that is already serving traffic. To roll back,
redeploy the exact fallback SHA verified in step 3. Keep the custom path and
flag on for that rollback and confirm the SHA and health after redeploying.
Keep the custom path and the flag on after rollback. The rollback is complete
when the verified fallback SHA is healthy with its review settings still in
effect. A clean snapshot of the watched branch is insufficient grounds for
clearing the path: a newer push can bring in the root `railway.toml` before
Railway builds the next revision.

Treat any return to dashboard settings, including the legacy-config cutoff, as
a separate rollout. Before handing back control, coordinate a hold on writes to
the watched branch and automatic deployments for that review service. Confirm
the exact planned revision and verify the saved builder, Dockerfile, start
command, pre-deploy command and health check for each service. Save
`bash release-tasks.sh --railway-review` or an equivalent enforced pre-deploy
guard that requires explicit review opt-in and prevents maps from migrating.
If the legacy root config can still take precedence on the planned revision,
keep the custom path or use a separate target where the root config cannot
apply.

While the hold is in place, verify a deployment of the planned revision under
dashboard settings in the isolated review environment. Read back its SHA,
health and effective commands. Verify that web runs the intended migrations
and maps skips them. Resume automatic deploys and branch updates only after
that verification succeeds and subsequent watched revisions will preserve the
same guard. If any prerequisite cannot be met, stop the handback. Keep the
verified custom configuration while supported, or keep automatic deployments
paused until a supported guarded configuration is verified.

`scripts/test/railway-review-config-test.sh` (run by the Infra (staging)
workflow) fails if either file uses a builder other than `DOCKERFILE`, if the
review file builds anything but `Dockerfile.review`,
changes or removes the review pre-deploy check, or changes the Puma start command,
at the top level or in any `[environments.<name>]` override. It also fails if
`railway.toml` stops building `Dockerfile.railway`, including through an
environment override.

Railway stops reading config-as-code files on **2027-01-01**. After that, the
dashboard settings (or `.railway/railway.ts` for staging) decide. Complete the
review-service handback checks above before relying on those saved settings or
removing the legacy files. Remove both files in the same change that retires
`scripts/test/railway-review-config-test.sh`, `scripts/lib/railway_config_check.py`,
its fixtures and the "Review services keep their own Railway config" step in
`.github/workflows/infra-staging.yml`. The test opens both files, so removing
only the files breaks that workflow.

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
