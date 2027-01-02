# EBWiki design bar

This is the bar for the **open source project**, not a graphic redesign.
It covers how we ship: review path, CI, leftover PRs, public tickets,
architecture, and (when a PR actually changes a screen) the existing
UI system. A hygiene PR that restyles pages is a misread of this file.

New work must fit this, or change this file in the same PR.

## Product

EBWiki documents cases of people of color killed by law enforcement. The
interface is a public archive first: readable case pages, search, agencies,
and contributor forms. Decorative redesign (Harbor, new CSS frameworks,
Hanami cutover) stays on draft spikes until the review path in
`docs/BOT_REVIEW_CLEANUP.md` is the one in use.

## Project design (required)

This is the main bar. Graphic polish is not.

- **One CI suite** on `main`: RSpec, RuboCop, Brakeman, markdown links.
  CodeQL is the security scan. That pair is merge truth.
- **First-pass comments:** CodeRabbit and Factory Droid review ready
  pull requests automatically. GitHub Copilot may also comment. Those
  comments are not an Approve and cannot replace a human.
- **One required Approve:** a human in `.github/CODEOWNERS` (currently
  `@gktreviewer`). Hosted review apps do not replace that.
- **Dependabot** for grouped patch/minor and security only. Semver-major
  is an explicit migration PR, not a weekly bump.
- **Ready list:** leftover Dependabot duplicates and agent rewrites are
  closed or drafted the same week. A landing PR is the named change plus
  the smallest unlock.
- **Roles:** Cursor implements. CodeRabbit, Factory Droid, and Copilot
  may leave first-pass comments. Humans Approve. Neither bot replaces
  a human Approve. Do not request Copilot as an Approver.
- **Libraries:** URL parsing, embed allowlists, and other non-view logic
  live in `lib/` (for example `VideoEmbed`), not in a page helper's
  private methods.
- **Public GitHub writing** is part of the project, same bar as product
  copy (see below).

A visual restyle, Harbor, Hanami, or a second CSS framework is a later
phase. It does not make this project “designed.”

## Visual system (keep; do not restyle in hygiene PRs)

- **Framework:** Bootstrap 3. The styles come from the `bootstrap-sass`
  gem through `@import "bootstrap"` in
  `app/assets/stylesheets/application.scss`, and the JavaScript is
  `vendor/javascript/bootstrap.js`. Simple Form uses the Bootstrap
  wrappers in `config/initializers/simple_form_bootstrap.rb`.
- **Layout:** `app/views/layouts/application.html.erb` — header, one
  `ebwiki-main` column, footer. New pages use this layout. The globe page
  uses `app/views/layouts/maps.html.erb`.
- **Color:** light Atlas blue. The values live in
  `app/assets/stylesheets/brand/tokens.scss` (see
  [`BRAND_SHEET.md`](../brand/ebwiki/BRAND_SHEET.md)). Do not introduce a
  second primary color.
- **Type:** self-hosted Public Sans.
- **Assets:** Propshaft, `importmap-rails` and Dart Sass (see
  [`DEVELOPMENT.md`](../DEVELOPMENT.md)). Per-feature sheets (`cases`,
  `maps`, `forms`, …) are imported by `application.scss`. Add a new
  sheet only for a new feature; do not dump one-off rules into
  `scaffolds.scss`.

Do not add Tailwind, Bootstrap 5, or a second component library on a
feature PR. That is a migration, same class as Puma 7 → 8.

## What a required check is

A **required check** has two outcomes: **pass** or **not done**. That
is stricter than a guideline or a preference, and it is not the same
as the name of a CI job. The change is incomplete until every
applicable check has been run and has passed. “Could not run it” is
**not done**.

Two kinds apply here:

- **Quality checks** (next section) — product checks you run: browser,
  shared state, empty/error, viewport, focus, copy.
- **Merge requirements** — GitHub checks that block merge: `CI`
  (RSpec, RuboCop, Brakeman, markdown links), CodeQL, and a human
  Approve from `.github/CODEOWNERS`. Copilot comments are review
  notes, not a merge requirement. A green markdown-link job is one
  merge requirement, not all of them.

If any applicable check has not been run, the work stays open. Do not
treat an incomplete check as a pass.

## Quality checks for UI changes

A UI PR is not done at “it looks fine on my laptop.” These six are the
quality checks:

1. **Browser check** the changed flow end to end: click, type, submit,
   navigate. A screenshot is not enough.
2. **Shared state:** if the change writes or derives data, open the other
   pages that read it (case show, search, agency, user).
3. **Empty and error:** blank search, failed save, unauthorized.
4. **Viewport:** the layout is Bootstrap 3 with the Atlas styles. Check a
   desktop width and a phone width when layout or CSS changed.
5. **Focus:** buttons, links, and form controls use `:focus-visible`
   with a 2px Atlas blue ring (`brand/atlas.scss`); the globe buttons use a
   dark one (`brand/map.scss`). Do not add
   `outline: 0` or `outline: none` on new controls.
6. **Copy:** case pages are about real people. No playful empty states,
   no joke alt text. Editor photo help asks for a healthy photo of the
   person, not a mug shot. Search with no matches says so plainly.

## Architecture bar

- Rails 8 on `main`. Semver-major gems are explicit migrations, not
  weekly Dependabot.
- Case search uses Postgres full-text search (`pg_search` on the generated
  weighted `cases.tsv` GIN index for blurb, city, overview, summary, and title
  tokens) plus title-only `pg_trgm` for common title typos. The trigram GIN index
  `index_cases_on_title_trgm` matches pg_search’s `coalesce(cast(title AS text), '')`
  expression so BitmapOr plans can use `index_cases_on_tsv` and the title index together.
  `CaseSearch` scopes via `search_text`,
  paginates with Kaminari, and orders non-blank queries by `pg_search_rank`
  descending, then `date`, then `id`. Blank or `*` queries match all cases and
  order by `date` then `id`; an optional `state_id` filter narrows results.
- Mailboxer / in-app messaging removal is draft #4411. Do not add new
  mailbox features.
- Polymorphic `linkable_type` / `linkable_id`: new `has_many :links`
  must use `as: :linkable`.
- CI (`RSpec`, `RuboCop`, `Brakeman`, markdown links) plus CodeQL is
  merge truth. CodeRabbit, Factory Droid, and Copilot may comment.
  Required Approve is a human reviewer (`CODEOWNERS`).

## Review quality

- First-pass comments: CodeRabbit and Factory Droid review ready pull
  requests automatically. GitHub Copilot may also comment. Leave all
  three on. These comments are not an Approve.
- One required Approve per PR: a human listed in
  `.github/CODEOWNERS` (currently `@gktreviewer`).
- You may type `@coderabbitai review` or `@droid` for a one-off review,
  including on a draft. Do not request Copilot as an Approver.
- Agent drafts that rewrite half the repo are closed or converted to
  draft the same week. A landing PR is the named change plus the
  smallest unlock (config, one cop, one spec helper).

## Public GitHub copy

Issue titles, pull request titles, descriptions, and comments are
public project writing. They follow the same bar as product copy.

- Complete sentences. Name the change, not the conversation that
  produced it.
- Do not quote private chat, Cursor transcripts, or first-person asides.
- Do not publish credentials, review logins, or dump-restore steps.
- A required review request is a human reviewer. CodeRabbit and Copilot
  comment on their own. You may type `@coderabbitai review` for a
  one-off review. No status chatter.

## How we avoid missing work

Overlooked items in this cleanup came from chasing the current
blocker (one bot, one PR, one comment) instead of checking the full
surface against this file. Mitigation is a written inventory, not
memory of the last pass.

Before a hygiene or UI PR is called done, list and check:

1. **Bots and workflows** under `.github/workflows/`, not only the
   file just deleted. On-demand hooks count.
2. **Open pull requests** — ready vs draft, Dependabot vs agent
   rewrite vs real feature. Ready-list noise is closed or drafted
   the same week.
3. **Public templates** that share the change: case show, search,
   agency, organization, maps, header, footer, and the case form.
   Grep is not enough if the first match is treated as the whole job.
4. **Public GitHub copy** on the tickets this work touches: titles,
   bodies, and comments. No chat quotes, no credentials.
5. **Stored values in HTML attributes** (`alt`, `title`, `content`,
   `href`). Escape with `ERB::Util.html_escape`, or show the name as
   visible text and use an empty `alt`. Do not pass a stored record
   into `link_to`; use a path helper with the record id. `strip_tags`
   alone does not clear CodeQL stored-XSS.
6. **The quality checks above**, including empty, error, focus, and
   a browser or request-spec check. A green markdown-link job is a
   merge requirement; it does not pass the quality checks.

## Later, not now

Archive UI quality on the current Bootstrap 3 system continues on
issue #4437, in its own landing PRs. Do not fold that work back into
the review-path PR.

Harbor (#4425), Hanami drafts, staff-tools, maps/photos, and a visual
redesign are later phases. They must use this review path and this
Bootstrap 3 system, or they must replace this file as part of an
explicit migration.
