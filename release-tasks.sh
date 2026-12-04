#!/usr/bin/env bash
# Runs before every deploy (Railway pre-deploy, Procfile release).
#
# Only schema migrations belong here. Never add db:seed, db:reset, db:setup,
# db:prepare, or db:schema:load: those would wipe or change case data on staging
# or production on every deploy.
set -euo pipefail

if [[ "${RAILS_ENV:-}" == "staging" ]] && ! bundle exec rails db:abort_if_pending_migrations >/dev/null 2>&1; then
  echo "*** Migrations pending: checking the backup receipt for this commit ***"
  bash scripts/release-backup-gate.sh
fi

echo "*** Running any new migrations ***"
bundle exec rails db:migrate