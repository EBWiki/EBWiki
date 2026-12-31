# EBWiki.org Development Documentation

Welcome to our developer documentation for EBWiki!  Thank you for committing to work with us on tackling
police brutality, racial bias in criminal justice systems, and other related topics through EBWiki. Below
you'll find links, notes, HOWTOs and other useful information about developing for EBWiki.org.

# Table of Contents
* [General Timeline for Contributing to EBWiki](#general-timeline-for-contributing-to-ebwiki)
* [Design bar](DESIGN.md)
* [Software development model](SOFTWARE_DEVELOPMENT.md)
* [Landing PRs](LANDING_PRS.md)
* [Getting EBWiki Up and Running Locally](#getting-ebwiki-up-and-running-locally)
* [Restoring Local Database from Production Backup](#restoring-local-database-from-production-backup)
* [Third-Party Services](#third-party-services)
* [Recaptcha](#recaptcha--local-development)
* [Annotate](#annotate)

## General Timeline for Contributing to EBWiki

Here's a general overview of the process for contributing to EBWiki, outlining specifically what you do and
what we do:

1. **You: Choose an issue to work on**
You're welcome to any issue that isn't assigned to someone else.  Be sure to check if the issue is part of a milestone or project - if that's the case, then this might be one of multiple issues that need to be performed in a certain order.
2. **You: Start working**
Once you've selected an issue, assign it to yourself and get started!  Be sure to start your work on a different branch - you won't be able to push to the main branch.
3. **You: Submit a pull request**
Once you're finished with your work, push it up and open a pull request (PR).  Note that in each PR, there's a checklist of things you need to do before submitting.  Not all of them will be applicable every time, but you should be able to check off at least the first two each time. (Hint: put an "X" in the brackets to check off an item).
4. **You: Pass automated testing and linting**
Once you submit your PR for review, GitHub Actions runs our `CI` workflow: RuboCop, RSpec, Brakeman, and markdown-link checks. CodeQL runs as a separate required security scan. CodeRabbit and Factory Droid review ready pull requests automatically and leave first-pass comments. GitHub Copilot may also leave comments. Those comments are not an Approve. Required Approve is a human reviewer from `.github/CODEOWNERS` (currently `@gktreviewer`). You may type `@coderabbitai review` or `@droid` for a one-off review, including on a draft. Do not request Copilot as an Approver. Public titles and descriptions should read as project copy, not chat. If everything passes, you will see a green check. If something fails, use the Details link, fix what you broke, and note leftover failures that are unrelated to your change.
5.  **We: Review the pull request**
Within two weeks, one of the maintainers of repo will review your PR themselves.  We'll provide some general suggestions on improving the code, ask what your motivations are behind certain changes, that type of thing.  At that point, there will be some back and forth as we put the finishing touches on your PR.
6.  **We: Merge the pull request**
Once the code is ready to go, one of the maintainers will merge your PR and delete the branch.  And that's it!  Your portion of the work is done, and if one of the maintainers hasn't closed your issue you can go ahead and do so.
7. **We: Check the changes on staging**
Whenever the main branch of the repo is updated, the latest changes are deployed to the staging version of the website.  We'll use staging to do one last check to make sure everything is still working.  If we don't like the changes shown on staging, or there's some weird unanticipated side effect, we'll create a new issue and assign it to you so you can get a first crack at it.
8. **We: deploy to production**
If everything looks great on staging, then we'll push the code to production within two weeks.  And with that, your code is be running live on [EBWiki](https://ebwiki.org)!

## Getting EBWiki Up and Running Locally

There are a number of guides available for running EBWiki in your local environment:
* [Running locally using a docker container](SETUP_LOCALLY.md)
* [Running locally using a text editor and terminal](SETUP_LOCALLY_FULLSTACK.md)
* TODO: Running EBWiki in a GitHub codespace (not written yet)

## Restoring Local Database from Production Backup

The EBWiki repo has a `db/seeds.rb` file that you can use to add some basic data to your local database for development purposes.  However, there may be times when you want your local database to have data similar to what you'd see in production (e.g, when working on analytics or search).  In that case, please leave a comment stating your need on your ticket and mention Rachel Green or Mark Nyon.

## Third-Party Services
* Postgres full-text search (`pg_search`) for searching cases, backed by the `cases.tsv` column.
* PostgreSQL 17+ (CI and Docker run 17; `db/structure.sql` requires 17+). `pg_trgm` is trusted on PostgreSQL 13+, so a database owner with `CREATE` can run `CREATE EXTENSION pg_trgm`; some managed hosts require preinstalling it.
* Redis
* Sumologic

## Recaptcha & Local Development

While in production we use [reCAPTCHA](https://www.google.com/recaptcha) to
prevent bots from sigining up for this service, in order to simplify
development, reCAPTCHA is disabled in development by default.  In order
to re-enable reCAPTCHA in development, remove the `config/initializers/recaptcha.rb`
file or comment out the following line:
```
config.skip_verify_env.push('development')
```

## Annotate
EBWiki uses the [annotate gem](https://github.com/ctran/annotate_models) in development to record the schema of our ActiveRecord models in the model files.  annotate is configured to run each time that `rails db:migrate` is run, and so each PR that includes a migration should also included an updated model file.  The schema is listed as comments at the bottom of the file.

## Pre-commit Hooks

EBWiki retains the [pre-commit gem](https://github.com/jish/pre-commit)'s built-in `ci` check as a migration guard. A legacy gem-installed hook refuses commits and tells developers to install the new launcher. The managed launcher runs the shared staged RuboCop and Brakeman checks exactly once when applicable. The hook does not boot Rails, run RSpec, or hit the database.

Install the hook once per independent clone (repo-local, idempotent). Linked worktrees share the hook directory, so installation into either a linked worktree or a clone with linked worktrees is refused. An already installed managed hook also refuses commits from a linked worktree. Use an independent clone instead.

```bash
script/install-pre-commit
```

Run the same static checks manually:

```bash
bundle exec rake pre_commit:static
# or
bundle exec ruby bin/ebwiki-pre-commit
```

Run static checks plus the full RSpec suite locally (CI still runs the authoritative full-tree jobs):

```bash
bundle exec rake pre_commit:full
```

Both scanners run in a temporary copy of the raw index blobs read by `git cat-file --batch`, so unstaged edits are never read and a file Git cannot read stops the commit. A staged symbolic link (shortcut) anywhere in the repository stops the scan, because it can point outside the temporary copy or never finish reading; replace it with an ordinary file. RuboCop accepts static repository-local settings and inherited files only. External or dynamic inheritance and custom requires are rejected; installed RuboCop plugins and their runtime dependencies must satisfy the staged lockfile, and the child Bundler process is frozen. Changing `.rubocop.yml`, `.rubocop_todo.yml`, `Gemfile`, or `Gemfile.lock` triggers a full-tree RuboCop pass. The hook runs Bundler frozen with auto-install off, so run `bundle install` yourself after changing the `Gemfile`. A `.bundle/config` inside the repository overrides those two settings, so the hook stops when it turns auto-install on or frozen off. It reads no Brakeman settings file at all, not even `config/brakeman.yml`, so a setting cannot skip checks or files or write reports, and it blocks when the staged lockfile requests a different Brakeman version than the one loaded. Brakeman runs when Ruby files under `app/`, `config/`, `lib/` or `db/migrate/`, view templates under `app/views/`, `Gemfile`, `Gemfile.lock`, or Brakeman config change. Markdown and license-only commits skip Brakeman. RuboCop validates the staged settings and discovers applicable targets before deciding whether it can skip linting; inherited settings changes still require a full scan even when the file has a documentation extension.

After updating from the old hook, run `script/install-pre-commit` before committing. A legacy-hook refusal is expected until this is done. The installer replaces a hook only when it is exactly the launcher it writes or an unedited hook written by `pre-commit install`. It leaves every other hook, including an edited EBWiki hook, and every symlink unchanged and returns an error. To replace such a hook, save any lines of your own, delete it and run the installer again. One limit remains: an old hook from `pre-commit install`, run by a Ruby without the `pre-commit` gem, can let a commit through with only a warning. The repository cannot change a hook already on your computer, so run the installer. A missing or third-party hook cannot be made trustworthy by these local checks; CI remains required.

Uncovered in the hook: JavaScript, CSS/SCSS, CoffeeScript, Slim, and ERB (legacy ESLint/CSSLint configs are not wired to npm scripts).

Brakeman warnings must match `config/brakeman.baseline.json` or a reviewed entry in `config/brakeman.ignore`. The hook reads both files from the staged snapshot, so an unstaged edit to either one can't approve a warning. A missing or malformed baseline or ignore file blocks the commit. CI runs the same baseline gate on the full tree.

Bypass the hook for exceptional work-in-progress commits with `git commit -n`. CI still runs when the hook is skipped.

Pull requests that change RuboCop or Brakeman configuration must fill in the **Style/security rule changes** section in the pull request template. So must pull requests that change the hook, scanner gate, disclosure check, `Rakefile` or CI workflow files that enforce these rules, and pull requests whose `Gemfile` or `Gemfile.lock` changes add, remove or re-version RuboCop, a RuboCop plugin, Brakeman or the pre-commit gem; other gem updates don't need it. CI fails when rule files change and the section is missing or still `None`.

The disclosure workflow is an advisory check during bootstrap: it evaluates the PR's own policy and is not independent evidence that a policy-changing PR complied. The nonauthor reviewer must read the exact policy/workflow diff. A future protected-base or separately controlled required verifier should be a separately reviewed change; never run untrusted PR code with privileged credentials.
