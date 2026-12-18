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

EBWiki uses the [pre-commit gem](https://github.com/jish/pre-commit) to run Rubocop, Brakeman, and RSpec before each commit. This helps catch issues locally before pushing to GitHub.

To install the pre-commit hook (run once after cloning or when setting up a new environment):

```bash
bundle exec pre-commit install
```

The hook runs `rubocop` directly and `rake pre_commit:ci`, which executes:
- **Rubocop** – Ruby style checker
- **Brakeman** – Security vulnerability scanner
- **RSpec** – Full test suite

To bypass the hook in exceptional cases (e.g., WIP commits), use `git commit -n`.

### Secret scanning

Secrets go to Doppler (`doppler secrets set NAME`), never into files. Every pull request runs [gitleaks](https://github.com/gitleaks/gitleaks) over its own commits (`.github/workflows/secret-scan.yml`), using the rules in `.gitleaks.toml`. It fails on API keys and tokens (including Doppler, Stripe and Cloudflare) and on committed `.tfvars`, `.tfstate`, `.env` and `.dev.vars` files, including empty, binary and renamed ones (`bin/git-hooks/check-secret-filenames`). Only `*.example` files and the root `.env.test` are exempt.

To catch a secret before it leaves your machine, install gitleaks and add the scan as the first step of the pre-commit hook Git actually runs:

```bash
hook="$(git rev-parse --git-path hooks/pre-commit)"
sed -i.bak '1a\
bin/git-hooks/pre-commit-secrets || exit 1
' "$hook"
```

`git rev-parse --git-path` follows `core.hooksPath` and linked worktrees. Run `bundle exec pre-commit install` first if that file doesn't exist yet. The line goes right after the hook's first line, so a found secret stops the commit, and the existing RuboCop, Brakeman and RSpec checks still decide the result otherwise. Appending it at the end instead would let a passing secret scan hide a failing check. Don't skip this check with `git commit -n`, because CI runs the same scan anyway. If it flags a real secret, unstage it, move the value to Doppler, and rotate the secret if it was ever pushed.
