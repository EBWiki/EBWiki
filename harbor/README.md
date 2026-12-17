# Harbor tasks for EBWiki

[Harbor](https://github.com/harbor-framework/harbor) scores coding agents on isolated EBWiki tasks. It does not replace `make run` or RSpec. See [docs/SPIKE_HARBOR.md](../docs/SPIKE_HARBOR.md) for the spike and recommended rollout.

## Prerequisites

- Python 3.12+
- [uv](https://docs.astral.sh/uv/) or pip
- Docker Engine 29+ with Compose V2 and Buildx (`docker compose`, `docker buildx`)

```bash
uv tool install harbor
```

## Dataset

`harbor/registry.json` defines the `ebwiki-dev` dataset. It lists five tasks: smoke, boot, spec-fix, and the add-model-annotation and docker-contributor-setup stubs. A new task needs an entry in `registry.json` and in the `TASKS` list in `.github/workflows/harbor.yml`. Paths are in-repo. Run the folder or the registry:

```bash
harbor run --path harbor/tasks --agent oracle --yes
harbor run --registry-path harbor/registry.json --agent oracle --yes
```

No paid model is required for oracle.

## Tasks

| Task | What it proves |
| --- | --- |
| `tasks/smoke-rails-version` | Image pull + `rails -v`. No database. |
| `tasks/boot-rails` | Eval image + Compose Postgres 17 / Redis 7. `rails runner` writes the app class. |
| `tasks/fix-failing-spec` | Agent (or oracle) makes a red RSpec example green. |

Shared Compose and the eval Dockerfile live in [`environments/ebwiki-dev/`](environments/ebwiki-dev/). Tasks that need sidecars copy those files into their own `environment/`. Case search is `pg_search` — do not add Elasticsearch.

## Run the smoke task (oracle)

The oracle agent runs `solution/solve.sh`. This checks that Harbor, Docker, and the published app image work together. No model API key is required.

```bash
harbor run --path harbor/tasks --include-task-name smoke-rails-version --agent oracle --yes
```

The smoke task can use a published `ebwiki/ebwiki:latest`. Boot and spec-fix `FROM ebwiki/ebwiki:dev` — build that locally with `docker compose build` (or `make build`) so Buildx does not pull a stale Hub image. Smoke writes `bundle exec rails -v` to `/tmp/rails_version.txt`.

## Boot and spec-fix (oracle)

These tasks start Postgres 17 + Redis 7 next to `main` with `network_mode = "public"`. Harbor allowlist cannot carry raw Postgres TCP (gost RST). `fix-failing-spec` bakes the red example into the eval image (Harbor 2026 runs `workdir/setup.sh` only for multi-step tasks). Oracle still needs no model key.

```bash
harbor run --path harbor/tasks --include-task-name boot-rails --agent oracle --yes
harbor run --path harbor/tasks --include-task-name fix-failing-spec --agent oracle --yes
```

Seeds only. Never restore a production dump into a Harbor sandbox.

CI validates task layout with `harbor/bin/check-tasks`, then runs every task twice, with no model API keys: the oracle agent must score 1.0 and the nop agent must score 0.0. Each job builds `ebwiki/ebwiki:dev` itself. `harbor/bin/check-run-result` reads each run's result table and also fails the gate when a trial never ran (`Trials 0`) or raised (`Exceptions` above 0), because Harbor reports `Mean: 0.000` for a crashed run too. Test it with `python3 -m unittest discover -s harbor/test -v`.

## Run a real agent (last)

Only after every oracle score is `1`:

```bash
export ANTHROPIC_API_KEY=...
harbor run --path harbor/tasks --include-task-name fix-failing-spec \
  --agent claude-code \
  --model anthropic/claude-sonnet-5 \
  --yes
```

Inspect trials with `harbor view ./jobs`.

## Adding a task

```bash
harbor task init smoke-example
```

Then move the generated directory under `harbor/tasks/`. For image-only tasks, set `[environment].docker_image = "ebwiki/ebwiki:latest"`. For database tasks, copy `environments/ebwiki-dev/` into the task `environment/` (Postgres and Redis only).

Add the task path to `registry.json`.
