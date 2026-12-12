#!/usr/bin/env bash
# Proves the secret guard works: in a throwaway repo with this repo's
# .gitleaks.toml and pre-commit hook, commits holding a fake Stripe test key or
# a secret file must be blocked, example files must pass, and the CI-style
# scan of a range holding the fake key must report a finding. Each check
# expects an exact exit status, so a scanner that fails to run can't pass as a
# detection. Needs gitleaks on PATH.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
scratch="$(mktemp -d)"
leak_status=3
failures=0

# check LABEL EXPECTED COMMAND...: EXPECTED is an exit status, or "error" for
# any status that is neither success nor a finding.
check() {
  local label="$1" expected="$2" status=0
  shift 2
  "$@" >/dev/null 2>&1 || status=$?
  if [[ "$expected" == error ]]; then
    [[ "$status" -ne 0 && "$status" -ne "$leak_status" ]] && expected="$status"
  fi
  if [[ "$status" == "$expected" ]]; then
    echo "ok: $label (exit $status)"
  else
    echo "FAIL: $label (expected exit $expected, got $status)"
    failures=$((failures + 1))
  fi
}

stage_and_commit() {
  git -C "$scratch" add -A
  (cd "$scratch" && bin/git-hooks/pre-commit-secrets) &&
    git -C "$scratch" commit -q --no-verify -m "$1"
}

range_scan() {
  (cd "$scratch" && "$repo_root/.github/scripts/scan-range.sh" "$1")
}

discard() {
  git -C "$scratch" reset -q --hard
  git -C "$scratch" clean -qfd
}

git -C "$scratch" init -q
git -C "$scratch" config user.email ci@example.test
git -C "$scratch" config user.name "Secret guard self-test"
mkdir -p "$scratch/bin/git-hooks"
cp "$repo_root/.gitleaks.toml" "$scratch/.gitleaks.toml"
cp "$repo_root/bin/git-hooks/pre-commit-secrets" "$repo_root/bin/git-hooks/check-secret-filenames" \
  "$scratch/bin/git-hooks/"
printf 'Scratch repo\n' >"$scratch/README.md"
git -C "$scratch" add -A
git -C "$scratch" commit -q -m "config"
start="$(git -C "$scratch" rev-parse HEAD)"

# Built at run time so this file holds no key-shaped string.
fake_key="sk_""test_$(head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"

printf 'STRIPE_SECRET_KEY=%s\n' "$fake_key" >"$scratch/config.rb"
check "fake Stripe test key is blocked" 1 stage_and_commit "key"
discard

printf 'cloudflare_api_token = "placeholder"\n' >"$scratch/prod.tfvars"
check ".tfvars file is blocked" 1 stage_and_commit "tfvars"
discard

: >"$scratch/local.tfvars"
check "empty .tfvars file is blocked" 1 stage_and_commit "empty tfvars"
discard

head -c 64 /dev/urandom >"$scratch/terraform.tfstate"
check "binary .tfstate file is blocked" 1 stage_and_commit "binary state"
discard

git -C "$scratch" mv README.md production.tfvars
check "rename to a .tfvars name is blocked" 1 stage_and_commit "rename"
discard

mkdir -p "$scratch/infra"
printf 'RAILS_ENV=test\n' >"$scratch/infra/.env.test"
check "nested .env.test is blocked" 1 stage_and_commit "nested env test"
discard

printf 'cloudflare_api_token = "replace-me"\n' >"$scratch/terraform.tfvars.example"
check ".tfvars.example file passes" 0 stage_and_commit "example"

printf 'RAILS_ENV=test\n' >"$scratch/.env.test"
check "root .env.test passes" 0 stage_and_commit "env test"

printf 'SECRET=value\n' >"$scratch/.env.production"
check ".env.production is blocked" 1 stage_and_commit "env prod"
discard

# CI mode: scan a commit range, as secret-scan.yml does on a pull request.
key_start="$(git -C "$scratch" rev-parse HEAD)"
printf 'STRIPE_SECRET_KEY=%s\n' "$fake_key" >"$scratch/config.rb"
git -C "$scratch" add -A && git -C "$scratch" commit -q --no-verify -m "key slipped past the hook"
check "CI range scan reports the fake key" "$leak_status" range_scan "${key_start}..HEAD"
check "CI range scan before the key passes" 0 range_scan "${start}..${key_start}"
check "CI range scan with a missing commit is an error, not a finding" error \
  range_scan "0123456789abcdef0123456789abcdef01234567..HEAD"

# A secret added only while resolving a merge conflict sits in neither parent.
merge_start="$(git -C "$scratch" rev-parse HEAD)"
git -C "$scratch" checkout -q -b side
printf 'side\n' >"$scratch/notes.txt"
git -C "$scratch" add notes.txt && git -C "$scratch" commit -q -m "side"
git -C "$scratch" checkout -q -
printf 'main\n' >"$scratch/notes.txt"
git -C "$scratch" add notes.txt && git -C "$scratch" commit -q -m "main"
git -C "$scratch" merge -q side >/dev/null 2>&1 || true
printf 'STRIPE_SECRET_KEY=%s\n' "$fake_key" >"$scratch/notes.txt"
git -C "$scratch" add notes.txt && git -C "$scratch" commit -q --no-verify -m "merge side"
check "CI range scan reports a key added in a merge resolution" "$leak_status" \
  range_scan "${merge_start}..HEAD"
check "CI range scan without the merge passes" 0 range_scan "${merge_start}..HEAD~1"

# A merge that resolves a conflict inside the exempt root .env.test is clean.
env_start="$(git -C "$scratch" rev-parse HEAD)"
git -C "$scratch" checkout -q -b env-side
printf 'RAILS_ENV=test\nSIDE=1\n' >"$scratch/.env.test"
git -C "$scratch" add .env.test && git -C "$scratch" commit -q -m "env side"
git -C "$scratch" checkout -q -
printf 'RAILS_ENV=test\nMAIN=1\n' >"$scratch/.env.test"
git -C "$scratch" add .env.test && git -C "$scratch" commit -q -m "env main"
git -C "$scratch" merge -q env-side >/dev/null 2>&1 || true
printf 'RAILS_ENV=test\nMAIN=1\nSIDE=1\n' >"$scratch/.env.test"
git -C "$scratch" add .env.test && git -C "$scratch" commit -q --no-verify -m "merge env side"
check "CI range scan passes a conflict resolution in root .env.test" 0 range_scan "${env_start}..HEAD"

# A secret file added and removed again within the range still counts.
gone_start="$(git -C "$scratch" rev-parse HEAD)"
: >"$scratch/terraform.tfstate"
git -C "$scratch" add -A && git -C "$scratch" commit -q --no-verify -m "add state"
git -C "$scratch" rm -q terraform.tfstate && git -C "$scratch" commit -q --no-verify -m "remove state"
check "CI range scan reports a secret file added and later removed" "$leak_status" \
  range_scan "${gone_start}..HEAD"

# The last-commit scan (manual runs) sees an empty secret file a merge adds.
git -C "$scratch" checkout -q -b dev-side
printf 'side\n' >"$scratch/side.txt"
git -C "$scratch" add side.txt && git -C "$scratch" commit -q -m "dev side"
git -C "$scratch" checkout -q -
git -C "$scratch" merge -q --no-ff --no-commit dev-side >/dev/null 2>&1
: >"$scratch/.dev.vars"
git -C "$scratch" add -A && git -C "$scratch" commit -q --no-verify -m "merge dev side"
check "Last-commit scan reports an empty secret file added in a merge" "$leak_status" range_scan -1

# An octopus merge can't be shown by remerge, so the scan refuses it.
octopus_start="$(git -C "$scratch" rev-parse HEAD)"
for branch in oct-a oct-b; do
  git -C "$scratch" checkout -q -b "$branch" "$octopus_start"
  printf '%s\n' "$branch" >"$scratch/$branch.txt"
  git -C "$scratch" add -A && git -C "$scratch" commit -q -m "$branch"
done
git -C "$scratch" checkout -q -b oct-main "$octopus_start"
git -C "$scratch" merge -q --no-ff --no-edit oct-a oct-b >/dev/null 2>&1
check "CI range scan with an octopus merge is an error, not a pass" 2 \
  range_scan "${octopus_start}..HEAD"
check "Last-commit scan of an octopus merge is an error, not a pass" 2 range_scan -1

# The file-name check takes its exemptions from the [allowlist] in .gitleaks.toml.
sed -i '/\\\.example\$/d' "$scratch/.gitleaks.toml"
printf 'SECRET=replace-me\n' >"$scratch/.env.example"
check ".env.example is blocked once the allowlist drops it" 1 stage_and_commit "example no longer exempt"
discard

if ((failures > 0)); then
  echo "$failures secret guard check(s) failed"
  exit 1
fi
echo "All secret guard checks passed"
