#!/usr/bin/env bash
# Runs before every deploy (Railway pre-deploy, Procfile release).
#
# Only schema migrations belong here. Never add db:seed, db:reset, db:setup,
# db:prepare, or db:schema:load: those would wipe or change case data on staging
# or production on every deploy.
set -euo pipefail

run_migrations="${EBWIKI_RUN_RELEASE_MIGRATIONS-true}"
if [[ "${RAILWAY_SERVICE_NAME:-}" == "ebwiki-maps" ]]; then
  run_migrations="${EBWIKI_RUN_RELEASE_MIGRATIONS-false}"
  if [[ "$run_migrations" == "true" ]]; then
    echo 'ebwiki-maps must not run release migrations' >&2
    exit 1
  fi
fi

case "$run_migrations" in
  true) ;;
  false)
    echo 'Skipping release migrations'
    exit 0
    ;;
  *)
    echo 'EBWIKI_RUN_RELEASE_MIGRATIONS must be true or false' >&2
    exit 1
    ;;
esac

echo "*** Running any new migrations ***"
bundle exec rails db:migrate
