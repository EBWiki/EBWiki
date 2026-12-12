#!/bin/bash
set -u

mkdir -p /logs/verifier

export RAILS_ENV="${RAILS_ENV:-test}"
export DATABASE_URL="${DATABASE_URL:-postgres://blackops:ebwiki@postgres:5432/blackops_test}"
export PGHOST="${PGHOST:-postgres}"
export PGUSER="${PGUSER:-blackops}"
export PGPASSWORD="${PGPASSWORD:-ebwiki}"
export PGDATABASE="${PGDATABASE:-blackops_test}"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

if [ ! -f /tmp/contributor_setup.txt ]; then
  echo 0 > /logs/verifier/reward.txt
  exit 0
fi

db_ready() {
  /usr/bin/psql --set ON_ERROR_STOP=1 -tAc \
    "SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'cases' LIMIT 1" \
    | grep -qx 1
}

if grep -q "Rails" /tmp/contributor_setup.txt && grep -qx "ready" /tmp/contributor_setup.txt && db_ready; then
  echo 1 > /logs/verifier/reward.txt
  exit 0
fi

echo 0 > /logs/verifier/reward.txt
exit 0