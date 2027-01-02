#!/usr/bin/env bash
# Runs before every deploy (Railway pre-deploy, Procfile release).
#
# Only schema migrations belong here. Never add db:seed, db:reset, db:setup,
# db:prepare, or db:schema:load: those would wipe or change case data on staging
# or production on every deploy.
set -euo pipefail

echo "*** Running any new migrations ***"
bundle exec rails db:migrate

if [ -n "${STORAGE_BUCKET:-}" ] || [ -n "${S3_BUCKET:-}" ]; then
  echo "*** Case portrait storage health check ***"
  bash scripts/staging-case-portraits-healthcheck.sh
fi