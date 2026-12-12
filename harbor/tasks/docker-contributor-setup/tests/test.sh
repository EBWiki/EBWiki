#!/bin/bash
set -u

mkdir -p /logs/verifier

export DATABASE_URL="${DATABASE_URL:-postgres://blackops:ebwiki@postgres:5432/blackops_test}"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

fail() {
  echo "$1"
  echo 0 > /logs/verifier/reward.txt
  exit 0
}

[ -f /tmp/contributor_setup.txt ] || fail "missing /tmp/contributor_setup.txt"
grep -q "Rails" /tmp/contributor_setup.txt || fail "no Rails version line"
grep -qx "ready" /tmp/contributor_setup.txt || fail "no ready marker"

# Database prep is part of the task: the test database must hold the
# schema (the cases table) and its recorded migrations.
CASES_TABLE="$(/usr/bin/psql --tuples-only --no-align --command "SELECT to_regclass('public.cases') IS NOT NULL" "$DATABASE_URL" 2>&1)"
[ "$CASES_TABLE" = "t" ] || fail "test database has no cases table: $CASES_TABLE"

MIGRATIONS="$(/usr/bin/psql --tuples-only --no-align --command "SELECT count(*) FROM schema_migrations" "$DATABASE_URL" 2>&1)"
case "$MIGRATIONS" in
  '' | *[!0-9]*) fail "could not count schema_migrations: $MIGRATIONS" ;;
esac
[ "$MIGRATIONS" -gt 0 ] || fail "schema_migrations is empty"

echo 1 > /logs/verifier/reward.txt
exit 0
