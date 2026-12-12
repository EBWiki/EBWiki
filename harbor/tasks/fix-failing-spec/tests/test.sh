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

# Single-step Harbor trials do not run workdir/setup.sh; load schema before maintain_test_schema!.
if ! /usr/bin/psql --set ON_ERROR_STOP=1 --file db/structure.sql "$DATABASE_URL"; then
  echo 0 > /logs/verifier/reward.txt
  exit 0
fi

mkdir -p spec/harbor

# Boot Rails for maintain_test_schema! without agent-writable support hooks or .rspec flags.
cat > spec/harbor/verifier_rails_helper.rb <<'RUBY'
# frozen_string_literal: true

ENV['RAILS_ENV'] ||= 'test'
ENV['PT_SILENCE_AR_COMPAT_WARNING'] = 'true'
require File.expand_path('../../config/environment', __dir__)
require 'rspec/rails'

ActiveRecord::Migration[5.2].maintain_test_schema!
RUBY

# Score against the original spec, not whatever the agent left on disk, so
# skipping the example or rewriting its assertion cannot earn credit.
cat > spec/harbor/addition_spec.rb <<'RUBY'
# frozen_string_literal: true

require_relative 'verifier_rails_helper'

RSpec.describe HarborAddition do
  it 'adds two integers' do
    expect(HarborAddition.add(2, 2)).to eq(4)
  end
end
RUBY

VERIFIER_RSPEC_OPTS="/logs/verifier/rspec_opts"
cat > "$VERIFIER_RSPEC_OPTS" <<'OPTS'
--color
--format documentation
OPTS

OUTPUT="$(RSPEC_OPTS= bundle exec rspec --options "$VERIFIER_RSPEC_OPTS" spec/harbor/addition_spec.rb 2>&1)"
STATUS=$?
printf '%s\n' "$OUTPUT"

# Exactly one example must run and pass: no failures and nothing pending.
if [ "$STATUS" -eq 0 ] && printf '%s\n' "$OUTPUT" | grep -qx '1 example, 0 failures'; then
  echo 1 > /logs/verifier/reward.txt
  exit 0
fi

echo 0 > /logs/verifier/reward.txt
exit 0
