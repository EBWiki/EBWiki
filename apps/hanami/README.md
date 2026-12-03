# EBWiki Hanami preview

This app reads the public case archive beside the Rails site. It does not replace ebwiki.org.

It serves:

- `GET /` and `GET /cases`
- `GET /cases/:slug`
- `GET /search?query=`
- `GET /maps`
- `GET /up` (process is up)
- `GET /health` (Postgres answers `SELECT 1`)

There are no write routes. Sign-in, mail, photo review, and editing stay on the Rails app until a later change.

## Run locally

From `apps/hanami`, with Postgres listening on `127.0.0.1` and trust authentication for the `postgres` user:

```bash
bundle install
bundle exec rake db:recreate
bundle exec puma -C config/puma.rb
```

Open http://127.0.0.1:2300

`db:recreate` only drops a database named `ebwiki_hanami` or `ebwiki_hanami_test` on localhost. It will not touch the Rails database.

To read a copy of the archive instead of the empty preview database, set `DATABASE_URL` in the environment of the process. Do not point it at the production Rails database. Do not commit that URL.

## Checks

```bash
bundle exec standardrb
bundle exec bundler-audit check --update
bundle exec rspec
```

## Deploy

Use a separate Railway service with root directory `apps/hanami`. The start command is `bundle exec puma -C config/puma.rb`. The health check path is `/up`.

Set `DATABASE_URL` and `HANAMI_ENV=production` on that service. Set `SENTRY_DSN` only if errors should be reported. With no DSN, the reporter does nothing.

Leave `HANAMI_SEND_MAIL` unset. This preview does not send mail.
