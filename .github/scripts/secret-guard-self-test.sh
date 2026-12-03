#!/usr/bin/env bash
# Proves the secret guard works: in a throwaway repo with this repo's
# .gitleaks.toml and pre-commit hook, a commit holding a fake Stripe test key
# or a .tfvars file must be blocked, example files must pass, and the CI-style
# scan of a range holding the fake key must fail. Needs gitleaks on PATH.
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
scratch="$(mktemp -d)"
failures=0

check() {
  local label="$1" expected="$2"
  shift 2
  if "$@" >/dev/null 2>&1; then actual=pass; else actual=blocked; fi
  if [[ "$actual" == "$expected" ]]; then
    echo "ok: $label ($actual)"
  else
    echo "FAIL: $label (expected $expected, got $actual)"
    failures=$((failures + 1))
  fi
}

stage_and_commit() {
  git -C "$scratch" add -A
  (cd "$scratch" && ./hook) && git -C "$scratch" commit -q --no-verify -m "$1"
}

git -C "$scratch" init -q
git -C "$scratch" config user.email ci@example.test
git -C "$scratch" config user.name "Secret guard self-test"
cp "$repo_root/.gitleaks.toml" "$scratch/.gitleaks.toml"
cp "$repo_root/bin/git-hooks/pre-commit-secrets" "$scratch/hook"
echo hook >"$scratch/.git/info/exclude"
git -C "$scratch" add .gitleaks.toml
git -C "$scratch" commit -q -m "config"
start="$(git -C "$scratch" rev-parse HEAD)"

# Built at run time so this file holds no key-shaped string.
fake_key="sk_""test_$(head -c 48 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' | head -c 24)"

printf 'STRIPE_SECRET_KEY=%s\n' "$fake_key" >"$scratch/config.rb"
check "fake Stripe test key is blocked" blocked stage_and_commit "key"
git -C "$scratch" reset -q --hard

printf 'cloudflare_api_token = "placeholder"\n' >"$scratch/prod.tfvars"
check ".tfvars file is blocked" blocked stage_and_commit "tfvars"
git -C "$scratch" reset -q && rm -f "$scratch/prod.tfvars"

printf 'cloudflare_api_token = "replace-me"\n' >"$scratch/terraform.tfvars.example"
check ".tfvars.example file passes" pass stage_and_commit "example"

printf 'RAILS_ENV=test\n' >"$scratch/.env.test"
check ".env.test passes" pass stage_and_commit "env test"

printf 'SECRET=value\n' >"$scratch/.env.production"
check ".env.production is blocked" blocked stage_and_commit "env prod"
git -C "$scratch" reset -q && rm -f "$scratch/.env.production"

# CI mode: scan a commit range, as secret-scan.yml does on a pull request.
printf 'STRIPE_SECRET_KEY=%s\n' "$fake_key" >"$scratch/config.rb"
git -C "$scratch" add -A && git -C "$scratch" commit -q --no-verify -m "key slipped past the hook"
check "CI range scan fails on the fake key" blocked \
  gitleaks git --redact --no-banner --config "$scratch/.gitleaks.toml" \
  --log-opts="--diff-merges=remerge ${start}..HEAD" "$scratch"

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
check "CI range scan fails on a key added in a merge resolution" blocked \
  gitleaks git --redact --no-banner --config "$scratch/.gitleaks.toml" \
  --log-opts="--diff-merges=remerge ${merge_start}..HEAD" "$scratch"
check "Range scan without the key passes" pass \
  gitleaks git --redact --no-banner --config "$scratch/.gitleaks.toml" \
  --log-opts="--diff-merges=remerge ${merge_start}..HEAD~1" "$scratch"

if ((failures > 0)); then
  echo "$failures secret guard check(s) failed"
  exit 1
fi
echo "All secret guard checks passed"
