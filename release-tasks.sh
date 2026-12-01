#!/usr/bin/env bash
set -euo pipefail

if [[ "${RAILS_ENV:-}" == "staging" ]] && ! bundle exec rails db:abort_if_pending_migrations >/dev/null 2>&1; then
  echo "*** Migrations pending: checking the backup receipt for this commit ***"
  bash scripts/release-backup-gate.sh
fi

echo "*** Running any new migrations ***"
bundle exec rails db:migrate

if [[ "${RAILS_ENV:-}" == "staging" ]]; then
  echo "*** Ensuring staging sample cases (idempotent) ***"
  bundle exec rails staging:sample_content
fi