#!/usr/bin/env bash
# Scans the commits in a range for secrets and secret files, the way CI does.
#   scan-range.sh BASE..HEAD   scan the commits in HEAD that aren't in BASE
#   scan-range.sh -1           scan the last commit
# Run from the top of the repo. Exit status: 0 clean, 3 secret found
# (gitleaks or the filename check), 2 the scan couldn't run (for example a
# missing commit, or an octopus merge, whose changes remerge can't show).
set -uo pipefail

range="${1:?usage: scan-range.sh BASE..HEAD | -1}"
leak_status=3
script_dir="$(cd "$(dirname "$0")" && pwd)"
check_names="$script_dir/../../bin/git-hooks/check-secret-filenames"

if [ "$range" != "-1" ]; then
  base="${range%%..*}"
  head="${range##*..}"
  for rev in "$base" "$head"; do
    if ! git rev-parse --verify --quiet "${rev}^{commit}" >/dev/null; then
      echo "scan-range: missing commit $rev" >&2
      exit 2
    fi
  done
fi

# remerge only rebuilds two-parent merges, so a merge of three or more branches
# would go unscanned. Fail closed and ask for a manual review instead.
if [ "$range" = "-1" ]; then
  octopus="$(git rev-list --no-walk --min-parents=3 HEAD)" || exit 2
else
  octopus="$(git rev-list --min-parents=3 "$range")" || exit 2
fi
if [ -n "$octopus" ]; then
  echo "scan-range: octopus merge $octopus can't be scanned; review it by hand" >&2
  exit 2
fi

echo "Checking new file names in $range"
names="$(mktemp)"
trap 'rm -f "$names"' EXIT
if [ "$range" = "-1" ]; then
  if git rev-parse --verify --quiet 'HEAD~1^{commit}' >/dev/null; then
    last_range='HEAD~1..HEAD'
  else
    last_range='HEAD'
  fi
  # remerge lists what a merge itself added, like the range path below.
  git log -z -1 --format= --name-only --diff-filter=ACMR --diff-merges=remerge "$last_range" >"$names" || exit 2
else
  # Every commit's new names, not just the end result, so a secret file added and
  # later removed is still caught. remerge lists what a merge itself added.
  git log -z --format= --name-only --diff-filter=ACMR --diff-merges=remerge "$range" >"$names" || exit 2
fi
"$check_names" <"$names"
status=$?
if [ "$status" -eq 1 ]; then
  exit "$leak_status"
elif [ "$status" -ne 0 ]; then
  exit 2
fi

echo "Scanning $range"
# remerge shows what each merge commit adds beyond its parents, such as a
# conflict resolution. Plain git log prints no patch for merges.
gitleaks git --redact --no-banner --exit-code "$leak_status" --config .gitleaks.toml \
  --log-opts="--diff-merges=remerge $range" .
status=$?
[ "$status" -eq 0 ] || [ "$status" -eq "$leak_status" ] || exit 2
exit "$status"
