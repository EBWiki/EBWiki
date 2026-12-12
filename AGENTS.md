# Agent instructions

EBWiki is a Rails 7 public archive. Durable team process lives here and in `.cursor/rules/`. Cursor team kit, Compound Engineering, and Superpowers may be installed on the machine; this repo vendors the **model**, not those plugin trees. Repo rules win on conflict.

## The loop

Plan → implement → verify → review → ship. One named change per landing PR.

When starting non-trivial work, use `.cursor/skills/software-development-loop/SKILL.md`. Always-on rules in `.cursor/rules/` are binding.

### 1. Plan before large work

If the work spans multiple areas, has an unclear approach, or would touch more than a handful of files, write a short plan first (`ce-plan` / Superpowers `writing-plans` when those skills are available). Independent subsystems get separate plans and separate PRs. Do not invent a UI restyle, archive sweep, or extra cleanup while planning a named change.

### 2. Implement the named change only

Match existing Rails patterns. Prefer `lib/` for non-view logic. Remove slop you introduced (`deslop`): extra comments, defensive noise, drive-by refactors. Thermo-nuclear questions are **review guidance** (simpler framing, no 1k-line file growth, no spaghetti conditionals, logic in the right layer). Do not run a full thermo-nuclear audit on every commit.

### 3. Debug from root cause

On failure, find the root cause before proposing a fix (Superpowers `systematic-debugging`). No shotgun patches.

### 4. Verify before claiming done

No completion claim without fresh evidence (Superpowers `verification-before-completion`). Ruby: the relevant RSpec examples, plus RuboCop on touched files. UI: exercise the changed flow in the browser or the closest substitute. Do not run the full Rails suite for docs-only work. Use `.cursor/skills/verifying-before-completion/SKILL.md`.

Before committing Ruby changes, run `bundle exec rubocop -a` on the changed files and commit any autocorrect fixes. Do not add an inline `rubocop:disable` just to get past CI; if a disable is truly needed, explain why in the pull request.

### 5. Review

Request review when the named change is verified. Receive review by checking the codebase, not by performative agreement. Merge Approve is a human in CODEOWNERS (`@gktreviewer`). Cursor implements. CodeRabbit and Factory Droid review ready pull requests automatically and leave first-pass comments only. Those comments are not an Approve. You may type `@coderabbitai review` or `@droid` for a one-off review, including on a draft. Do not request Copilot as an Approver. Do not self-Approve.

Subagent-driven development only when there is an implementation plan with mostly independent tasks in this session. Do not spawn subagents for a tightly coupled one-concern change.

### 6. Ship

A landing PR is the named change plus the smallest unlock. If the diff is mixed or too large to review, split (`make-pr-easy-to-review`: do not polish around an unreviewable PR). See `.cursor/rules/landing-pr.mdc` and `.cursor/skills/splitting-oversized-prs/SKILL.md`.

PR title and body are project writing: complete sentences, name the change, no chat or first-person asides. Follow `ce-commit-push-pr` conventions when that skill is available. Do not add Compound Engineering branding unless `.compound-engineering/config.yaml` explicitly turns it on (this repo keeps it off).

## Merging PRs

Every agent that approves or merges a pull request in this repo follows the same merge gate, including Claude and OpenBot. No agent gets a lighter gate because it runs outside Grok Bot. Cloud coding agents never approve or merge.

On the latest commit, all of these must hold before a merge:

- An outside review agent (Droid, Bugbot, CodeRabbit or Copilot) finished clean on that commit. A skipped, quota-limited or neutral run does not count, and neither does a review of an earlier commit.
- A fresh review with the code review rubric is Approve-recommended with no hard blockers. The full rubric lives in the skills repo at [grok-bot/code-review-rubric/SKILL.md](https://github.com/mnyon-grandkru/skills/blob/main/grok-bot/code-review-rubric/SKILL.md).
- Zero open review threads.
- CI is green.
- gktreviewer approved, or a substitute that is not the author and is logged in the Linear ticket with its login, the reason and the commit. Every approval body records the rubric verdict and the score out of 18.
- A visual proof of success comment is on the pull request for that commit (see below).

Still needs Mark's own go: EBWiki go-live, publishing to a live client domain, production deploys, DNS, paid hosting, and database wipe or reseed.

### Visual proof of success

Every pull request carries screenshots that show the change working.

- Post one pull request comment titled `Visual proof @ <short sha>` with embedded screenshots that show the change working on the latest commit, and one line per image saying what it shows. A new push needs a new proof comment on the new commit.
- After merge, add a screenshot of the live path (the staging or production page, or the merged file on main) to the same thread or a follow-up comment.
- A missing image, an image of the wrong commit, or an image that does not show the change working blocks the merge.

## Writing for people

Before writing any PR title, PR description, commit message, or doc, follow `.cursor/skills/humanify/SKILL.md`.

## Do not

- Vendor plugin caches or copy TypeScript-only rules (`no-inline-imports`, exhaustive-switch) unless this change actually edits TypeScript.
- Restyle UI or sweep archive views unless that is the named change.
- Mark unrelated cleanup goals complete from a standards or docs PR.
