#!/usr/bin/env bash
# Runs before every deploy (Railway pre-deploy, Procfile release).
#
# Only schema migrations belong here. Never add db:seed, db:reset, db:setup,
# db:prepare, or db:schema:load: those would wipe or change case data on staging
# or production on every deploy.
set -euo pipefail

if [[ "${RAILS_ENV:-}" == "staging" ]]; then
  echo "*** Running pending migrations, if any, after the backup receipt check ***"
  bundle exec rails staging:migrate_with_backup_gate
else
  echo "*** Running any new migrations ***"
  bundle exec rails db:migrate
fi
