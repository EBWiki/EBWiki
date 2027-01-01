#!/usr/bin/env bash
# Assert Docker Hub publish profile and workflow wiring.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORKFLOW="${ROOT}/.github/workflows/publish_docker_image.yml"
PROFILE="${ROOT}/scripts/ci/docker_publish_profile.sh"

python3 - "${WORKFLOW}" "${PROFILE}" <<'PY'
import re
import subprocess
import sys
from pathlib import Path

workflow = Path(sys.argv[1]).read_text()
profile = Path(sys.argv[2])

if "publish-docker-${{ github.event_name }}-${{ github.ref }}-${{ github.run_id }}" not in workflow:
    sys.exit("each publish run needs a distinct concurrency group (include run_id)")

if "scan_image:" not in workflow:
    sys.exit("missing pull_request scan_image job")

if "docker_publish_profile.sh" not in workflow:
    sys.exit("publish job must use docker_publish_profile.sh")

if re.search(r"^\s+ebwiki/ebwiki:latest\s*$", workflow, re.MULTILINE):
    sys.exit("hard-coded ebwiki/ebwiki:latest tag line must not appear")

if "steps.profile.outputs.latest" not in workflow:
    sys.exit(":latest enable must use publish profile output")

if "Validate semver release tag" in workflow:
    sys.exit("removed step should be replaced by docker_publish_profile.sh")

if "{{git_url}}" in workflow or "{{sha}}" in workflow:
    sys.exit("workflow must not use unexpanded metadata-action label templates")

if "ignore-unfixed" not in workflow and "trivy_scan_image.sh" not in workflow:
    sys.exit("vulnerability scans must use ignore-unfixed via trivy_scan_image.sh")

profile_text = profile.read_text()
if "RELEASE_PRERELEASE" not in profile_text or "is_stable_semver" not in profile_text:
    sys.exit("publish profile must gate :latest on stable (non-prerelease) semver tags")


def run_profile(event, ref, release_tag="", prerelease="false"):
    env = {
        "GITHUB_EVENT_NAME": event,
        "GITHUB_REF": ref,
        "GITHUB_OUTPUT": subprocess.check_output(["mktemp"], text=True).strip(),
    }
    if release_tag:
        env["RELEASE_TAG_NAME"] = release_tag
        env["RELEASE_PRERELEASE"] = prerelease
    subprocess.run(
        ["bash", str(profile),],
        env=env,
        check=True,
        cwd=profile.parent.parent.parent,
    )
    out = Path(env["GITHUB_OUTPUT"]).read_text()
    return dict(line.split("=", 1) for line in out.splitlines() if "=" in line)


main = run_profile("push", "refs/heads/main")
if main.get("main") != "true" or main.get("latest") == "true":
    sys.exit(f"main push profile wrong: {main}")

stable = run_profile("push", "refs/tags/v1.2.3")
if stable.get("latest") != "true" or stable.get("semver") != "true":
    sys.exit(f"stable tag profile wrong: {stable}")

pre = run_profile("push", "refs/tags/v1.2.3-rc.1")
if pre.get("latest") == "true" or pre.get("semver") != "true":
    sys.exit(f"prerelease tag profile wrong: {pre}")

rel_pre = run_profile("release", "refs/tags/v1.0.0-beta.1", "v1.0.0-beta.1", "true")
if rel_pre.get("latest") == "true":
    sys.exit(f"GitHub prerelease must not set latest: {rel_pre}")

rel_stable = run_profile("release", "refs/tags/v2.0.0", "v2.0.0", "false")
if rel_stable.get("latest") != "true":
    sys.exit(f"stable GitHub release must set latest: {rel_stable}")
PY

echo "docker publish tag policy checks passed"