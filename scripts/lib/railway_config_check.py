#!/usr/bin/env python3
"""Check that staging and the review services read separate Railway configs.

Usage: railway_config_check.py STAGING_TOML REVIEW_TOML
Exits 0 when both files follow the rules below, 1 with one line per problem.
Rules apply to the top level and to every [environments.<name>] override.
"""
import sys
import tomllib

STAGING_DOCKERFILE = "Dockerfile.railway"
REVIEW_DOCKERFILE = "Dockerfile.review"
PUMA_START = "bundle exec puma -C config/puma.rb"
BUILDER = "DOCKERFILE"
STAGING_PREDEPLOY = ["bash", "release-tasks.sh"]
REVIEW_PREDEPLOY = ["bash release-tasks.sh --railway-review"]


def load(path):
    with open(path, "rb") as handle:
        return tomllib.load(handle)


def scopes(config):
    """Yield (label, section) for the top level and each environment override."""
    yield "top level", config
    for name, override in config.get("environments", {}).items():
        yield f"environment {name}", override


def shape_problems(kind, config):
    """Every section the rules read must be a table, or the other checks can't run."""
    problems = []
    environments = config.get("environments", {})
    if not isinstance(environments, dict):
        return [f"{kind} config: [environments] must be a table"]
    for name, override in environments.items():
        if not isinstance(override, dict):
            problems.append(f"{kind} config: [environments.{name}] must be a table")
    if problems:
        return problems
    for label, section in scopes(config):
        for key in ("build", "deploy"):
            if key in section and not isinstance(section[key], dict):
                problems.append(f"{kind} config ({label}): [{key}] must be a table")
    return problems


def builder_problems(kind, config):
    """Both files must use the Dockerfile builder, top level and in every override."""
    problems = []
    for label, section in scopes(config):
        builder = section.get("build", {}).get("builder")
        if (label == "top level" or builder is not None) and builder != BUILDER:
            problems.append(f"{kind} config ({label}) must use builder {BUILDER}")
    return problems


def staging_problems(config):
    problems = builder_problems("staging", config)
    if config.get("build", {}).get("dockerfilePath") != STAGING_DOCKERFILE:
        problems.append(f"staging config must build {STAGING_DOCKERFILE}")
    for label, section in scopes(config):
        path = section.get("build", {}).get("dockerfilePath")
        if label != "top level" and path is not None and path != STAGING_DOCKERFILE:
            problems.append(f"staging config ({label}) must build {STAGING_DOCKERFILE}")
        deploy = section.get("deploy", {})
        if (label == "top level" or "preDeployCommand" in deploy) and deploy.get(
            "preDeployCommand"
        ) != STAGING_PREDEPLOY:
            problems.append(f"staging config ({label}) must run bash release-tasks.sh before deploy")
    return problems


def review_problems(config):
    problems = builder_problems("review", config)
    for label, section in scopes(config):
        top = label == "top level"
        build = section.get("build", {})
        deploy = section.get("deploy", {})
        path = build.get("dockerfilePath")
        if (top or path is not None) and path != REVIEW_DOCKERFILE:
            problems.append(f"review config ({label}) must build {REVIEW_DOCKERFILE}")
        predeploy = deploy.get("preDeployCommand")
        if (top or "preDeployCommand" in deploy) and predeploy != REVIEW_PREDEPLOY:
            problems.append(
                f"review config ({label}) must run release-tasks.sh --railway-review before deploy"
            )
        if {"healthcheckPath", "healthcheckTimeout"} & deploy.keys():
            problems.append(f"review config ({label}) must inherit service health checks")
        start = deploy.get("startCommand")
        if (top or start is not None) and start != PUMA_START:
            problems.append(f"review config ({label}) must set startCommand to '{PUMA_START}'")
    return problems


def main(argv):
    if len(argv) != 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    staging, review = load(argv[1]), load(argv[2])
    problems = shape_problems("staging", staging) + shape_problems("review", review)
    if not problems:
        problems = staging_problems(staging) + review_problems(review)
    for problem in problems:
        print(f"FAIL: {problem}")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
