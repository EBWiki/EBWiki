#!/usr/bin/env python3
"""Check that staging and the review services read separate Railway configs.

Usage: railway_config_check.py STAGING_TOML REVIEW_TOML
Exits 0 when both files follow the rules below, 1 with one line per problem.
"""
import sys
import tomllib

STAGING_DOCKERFILE = "Dockerfile.railway"
REVIEW_DOCKERFILE = "Dockerfile.review"


def load(path):
    with open(path, "rb") as handle:
        return tomllib.load(handle)


def staging_problems(config):
    problems = []
    if config.get("build", {}).get("dockerfilePath") != STAGING_DOCKERFILE:
        problems.append(f"staging config must build {STAGING_DOCKERFILE}")
    return problems


def review_problems(config):
    problems = []
    build = config.get("build", {})
    deploy = config.get("deploy", {})
    if build.get("dockerfilePath") != REVIEW_DOCKERFILE:
        problems.append(f"review config must build {REVIEW_DOCKERFILE}")
    if "preDeployCommand" in deploy:
        problems.append("review config must not set preDeployCommand (each service keeps its own)")
    if not deploy.get("startCommand"):
        problems.append("review config must set startCommand")
    return problems


def main(argv):
    if len(argv) != 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    problems = staging_problems(load(argv[1])) + review_problems(load(argv[2]))
    for problem in problems:
        print(f"FAIL: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
