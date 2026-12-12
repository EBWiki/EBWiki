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

# Score against the original spec, not whatever the agent left on disk, so
# skipping the example or rewriting its assertion cannot earn credit.
mkdir -p spec/harbor
cat > spec/harbor/addition_spec.rb <<'RUBY'
# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HarborAddition do
  it 'adds two integers' do
    expect(HarborAddition.add(2, 2)).to eq(4)
  end
end
RUBY

# --options /dev/null ignores an agent-written .rspec (for example --dry-run).
OUTPUT="$(bundle exec rspec --options /dev/null spec/harbor/addition_spec.rb 2>&1)"
STATUS=$?
printf '%s\n' "$OUTPUT"

# Check the method itself in plain Ruby, outside RSpec, so a support file
# that stubs HarborAddition.add cannot fake a pass. Trust exit status only;
# require post-load verification so the implementation cannot print and exit.
DIRECT_STATUS=1
if ruby -e '
  verified = false
  at_exit { exit(1) unless verified }
  load "lib/harbor_addition.rb"
  exit(1) unless HarborAddition.add(2, 2) == 4
  exit(1) unless HarborAddition.add(3, 5) == 8
  exit(1) unless HarborAddition.add(-1, 1).zero?
  verified = true
' >/dev/null 2>&1; then
  DIRECT_STATUS=0
fi
echo "direct check: $([ "$DIRECT_STATUS" -eq 0 ] && printf true || printf false)"

# Exactly one example must run and pass: no failures and nothing pending.
if [ "$STATUS" -eq 0 ] && printf '%s\n' "$OUTPUT" | grep -qx '1 example, 0 failures' && [ "$DIRECT_STATUS" -eq 0 ]; then
  echo 1 > /logs/verifier/reward.txt
  exit 0
fi

echo 0 > /logs/verifier/reward.txt
exit 0
