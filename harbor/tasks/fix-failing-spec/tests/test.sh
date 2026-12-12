#!/bin/bash
set -u

mkdir -p /logs/verifier

cd /usr/src/ebwiki

export RAILS_ENV="${RAILS_ENV:-test}"
export DATABASE_URL="${DATABASE_URL:-postgres://blackops:ebwiki@postgres:5432/blackops_test}"
export PGHOST="${PGHOST:-postgres}"
export PGUSER="${PGUSER:-blackops}"
export PGPASSWORD="${PGPASSWORD:-ebwiki}"
export PGDATABASE="${PGDATABASE:-blackops_test}"
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:${PATH:-}"

RSPEC_JSON=/tmp/harbor-fix-failing-spec-rspec.json

if bundle exec rspec spec/harbor/addition_spec.rb \
  --fail-if-no-examples \
  --format json \
  --out "${RSPEC_JSON}" \
  && ruby -rjson -e "
    data = JSON.parse(File.read(ARGV[0]))
    summary = data.fetch('summary')
    exit 1 if summary['example_count'].to_i < 1
    exit 1 unless summary['failure_count'].to_i.zero?
    exit 1 unless summary['pending_count'].to_i.zero?
    passed = data.fetch('examples').any? do |example|
      example['description'] == 'adds two integers' && example['status'] == 'passed'
    end
    exit 1 unless passed
  " "${RSPEC_JSON}"; then
  echo 1 > /logs/verifier/reward.txt
  exit 0
fi

echo 0 > /logs/verifier/reward.txt
exit 0
