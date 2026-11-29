# Builds ebwiki/ebwiki:dev for Harbor CI on top of the repo's own image
# (tagged ebwiki/ebwiki:app). The repo Dockerfile has no PostgreSQL client
# and skips the test gems, and the ebwiki-dev tasks need both: psql loads
# db/structure.sql, pg_dump rewrites it after a migration, and the spec task
# needs capybara. Replace this file with `docker compose build web` once the
# Compose setup (#4473) is on this base.
FROM ebwiki/ebwiki:app

# pg_dump refuses a newer server, so the client must match the Postgres 17
# sidecar in docker-compose.yaml. Debian's own package is version 15.
RUN apt-get update -qq \
    && apt-get install -y --no-install-recommends ca-certificates curl \
    && install -d /usr/share/postgresql-common/pgdg \
    && curl -fsSL -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc \
       https://www.postgresql.org/media/keys/ACCC4CF8.asc \
    && . /etc/os-release \
    && echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
       > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update -qq \
    && apt-get install -y --no-install-recommends postgresql-client-17 \
    && rm -rf /var/lib/apt/lists/*

# The repo image ran `bundle install --without test production`, which bundler
# remembers. The environment variable takes precedence over that setting.
ENV BUNDLE_WITHOUT=production
RUN bundle install
