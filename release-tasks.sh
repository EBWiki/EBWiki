#!/usr/bin/env bash
# Runs before every deploy (Railway pre-deploy, Procfile release).
#
# Only schema migrations belong here. Never add db:seed, db:reset, db:setup,
# db:prepare, or db:schema:load: those would wipe or change case data on staging
# or production on every deploy.
set -euo pipefail

review_service="${RAILWAY_PROJECT_NAME:-}:${RAILWAY_SERVICE_NAME:-}"
if [[ "$review_service" == "ebwiki-friendly-photos-review:ebwiki-maps" &&
      "${1:-}" != "--railway-review" ]]; then
  echo 'ebwiki-maps must use the guarded review release command' >&2
  exit 1
fi

run_migrations=true
if [[ "${1:-}" == "--railway-review" ]]; then
  case "$review_service" in
    ebwiki-friendly-photos-review:ebwiki-web|ebwiki-friendly-photos-review:ebwiki-maps) ;;
    *)
      echo 'Review configuration requires an EBWiki Railway review service' >&2
      exit 1
      ;;
  esac

  if [[ "${EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG:-}" != "true" ]]; then
    echo 'Set EBWIKI_ENABLE_RAILWAY_REVIEW_CONFIG=true to activate the review configuration' >&2
    exit 1
  fi

  if [[ "$RAILWAY_SERVICE_NAME" == "ebwiki-maps" ]]; then
    run_migrations="${EBWIKI_RUN_RELEASE_MIGRATIONS-false}"
    if [[ "$run_migrations" == "true" ]]; then
      echo 'ebwiki-maps must not run release migrations' >&2
      exit 1
    fi
  else
    run_migrations="${EBWIKI_RUN_RELEASE_MIGRATIONS-true}"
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
