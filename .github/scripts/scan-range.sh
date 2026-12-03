#!/usr/bin/env bash
# Scans the commits in a range for secrets and secret files, the way CI does.
#   scan-range.sh BASE..HEAD   scan the commits in HEAD that aren't in BASE
#   scan-range.sh -1           scan the last commit
# Run from the top of the repo. Exit status: 0 clean, 3 secret found
# (gitleaks or the filename check), 2 the scan couldn't run (for example a
# missing commit).
set -uo pipefail

range="${1:?usage: scan-range.sh BASE..HEAD | -1}"
leak_status=3
script_dir="$(cd "$(dirname "$0")" && pwd)"
check_names="$script_dir/../../bin/git-hooks/check-secret-filenames"

if [ "$range" = "-1" ]; then
  names_cmd=(git diff-tree --no-commit-id --name-only -z -r --root --diff-filter=ACMR HEAD)
else
  base="${range%%..*}"
  head="${range##*..}"
  for rev in "$base" "$head"; do
    if ! git rev-parse --verify --quiet "${rev}^{commit}" >/dev/null; then
      echo "scan-range: missing commit $rev" >&2
      exit 2
    fi
  done
  names_cmd=(git diff --name-only -z --diff-filter=ACMR "$base...$head")
fi

echo "Checking new file names in $range"
names="$(mktemp)"
trap 'rm -f "$names"' EXIT
"${names_cmd[@]}" >"$names" || exit 2
"$check_names" <"$names" || exit "$leak_status"

echo "Scanning $range"
# remerge shows what each merge commit adds beyond its parents, such as a
# conflict resolution. Plain git log prints no patch for merges.
gitleaks git --redact --no-banner --exit-code "$leak_status" --config .gitleaks.toml \
  --log-opts="--diff-merges=remerge $range" .
status=$?
[ "$status" -eq 0 ] || [ "$status" -eq "$leak_status" ] || exit 2
exit "$status"
