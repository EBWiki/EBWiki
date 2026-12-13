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


def load(path):
    with open(path, "rb") as handle:
        return tomllib.load(handle)


def scopes(config):
    """Yield (label, section) for the top level and each environment override."""
    yield "top level", config
    for name, override in config.get("environments", {}).items():
        yield f"environment {name}", override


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
    for label, section in list(scopes(config))[1:]:
        path = section.get("build", {}).get("dockerfilePath")
        if path is not None and path != STAGING_DOCKERFILE:
            problems.append(f"staging config ({label}) must build {STAGING_DOCKERFILE}")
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
        if "preDeployCommand" in deploy:
            problems.append(
                f"review config ({label}) must not set preDeployCommand (each service keeps its own)"
            )
        start = deploy.get("startCommand")
        if (top or start is not None) and start != PUMA_START:
            problems.append(f"review config ({label}) must set startCommand to '{PUMA_START}'")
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
