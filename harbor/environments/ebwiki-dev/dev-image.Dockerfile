# Builds ebwiki/ebwiki:dev for Harbor CI on top of the repo's own image
# (tagged ebwiki/ebwiki:app). The repo Dockerfile has no postgresql-client
# and skips the test gems, and the ebwiki-dev tasks need both: psql loads
# db/structure.sql and the spec task needs capybara. Replace this file with
# `docker compose build web` once the Compose setup (#4473) is on this base.
FROM ebwiki/ebwiki:app

RUN apt-get update -qq \
    && apt-get install -y --no-install-recommends postgresql-client \
    && rm -rf /var/lib/apt/lists/*

RUN bundle config set --global without production \
    && bundle install
