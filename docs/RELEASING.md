# Releasing

EBWiki ships one batch per day. Each batch gets a version number (semantic versioning, `vMAJOR.MINOR.PATCH`) and a changelog entry that is written for you from the pull request titles that landed that day.

Tooling: [release-please](https://github.com/googleapis/release-please) ([docs](https://github.com/googleapis/release-please/blob/main/docs/manifest-releaser.md)) and the [release-please action](https://github.com/googleapis/release-please-action). Titles are checked by [action-semantic-pull-request](https://github.com/amannn/action-semantic-pull-request).

## The daily flow

1. People and bots merge pull requests to `main` as usual (squash merge).
2. After every merge to `main`, release-please keeps **one open pull request** titled `chore(main): release X.Y.Z`. It lists everything merged since the last release, picks the version bump, edits `CHANGELOG.md` and `version.txt`, and updates `.release-please-manifest.json`.
3. **Mark merging that release pull request is the release go.** Merging it creates the tag `vX.Y.Z` and the GitHub Release with the same notes. Do it once a day to keep one batch per day.
4. If there is nothing releasable (only hidden types, see below), no release pull request appears.

Before merging the release pull request you can edit its description and the `CHANGELOG.md` text **inside that pull request** (push to the `release-please--branches--main` branch or edit the file in the GitHub web editor on that branch). Reword anything that reads badly. Do not hand-edit `CHANGELOG.md` on `main` after a release, because release-please writes the next entry on top of what is there and an edit on `main` can conflict with it or be overwritten.

To pick a version yourself, put `Release-As: 2.0.0` in the body of any commit on `main`, or push an empty commit with that footer. Normal bumps need no action.

## Pull request titles

Pull request titles follow [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/). The squash-merge commit takes the title, and the version bump and changelog line come from it. The `PR title` check fails a pull request whose title does not match.

Format: `type(optional scope): summary`, for example `fix(admin): keep the working login when a password reset fails`.

| Type | Use for | Version bump | Changelog section |
|---|---|---|---|
| `feat` | something a user can now do | minor | Added |
| `fix` | a bug a user could hit | patch | Fixed |
| `perf` | faster, same behavior | patch | Changed |
| `revert` | undo an earlier change | per change | Fixed |
| `build`, `deps` | dependencies and build tooling | patch (a batch of only dependency updates still gets a release, so security updates ship) | Behind the scenes |
| `refactor`, `docs`, `test`, `ci`, `chore` | internal work | none, and no release by themselves | hidden |

A breaking change adds `!` after the type, for example `feat(api)!: require a key for case exports`, and a `BREAKING CHANGE:` line in the pull request body. That is a major bump.

Write the summary so an editor can read it as a changelog line: imperative, plain English, no ticket numbers. Dependabot pull requests are prefixed `build(deps)` (or `ci(deps)` for GitHub Actions, which stays hidden) by `.github/dependabot.yml`.

A pull request with a single commit is checked twice: GitHub may offer that commit message instead of the title when squashing, so the commit message must also be a Conventional Commit and match the title.

## Where the version shows up

- `version.txt` and `.release-please-manifest.json` hold the current version.
- Git tags `vX.Y.Z` and GitHub Releases are created by the release.
- The first release continues from `v1.0.1` (the existing 2023 tag). `last-release-sha` in `release-please-config.json` makes the first changelog start at the commit where this was set up instead of listing years of history. Remove that line after the first release.

## Deploys

Staging (staging.ebwiki.org) is deployed by Railway, which watches `main` and builds on every merge (see [Railway staging](STAGING_RAILWAY.md)). There is no GitHub Actions deploy workflow to hang a release on, so **today every merge still deploys to staging and the release only tags a version**. This pull request does not change that and adds no production deploy.

To make staging update once a day, pick one:

- In Railway, point the staging service at a `staging` branch, and run a small workflow on `release: published` that moves `staging` to the release tag. Releases are made with a GitHub App token (see Tokens and checks), so a `release: published` workflow does fire.
- Or keep Railway on `main` and treat the tag as the record of "what was reviewed and approved today".

## Tokens and checks

The release workflow does not use the built-in `GITHUB_TOKEN`, because pull requests and tags made with it do not start other workflows. Instead each run:

1. Fetches the Grand Kru Factory GitHub App id and private key from Doppler (project `gha-release-please`, config `prd`), using a read-only Doppler service token stored as the repository secret `DOPPLER_TOKEN_RELEASE`. The key itself is never stored in GitHub, and the values are masked in logs.
2. Mints a one-hour installation token with [actions/create-github-app-token](https://github.com/actions/create-github-app-token), limited to this repository with `contents: write` and `pull-requests: write`, and revokes it when the job ends.
3. Gives that token to release-please.

So release pull requests and tags start the normal checks (`rspec`, `rubocop`, `brakeman`, `PR title`), and a `release: published` workflow will fire. There is no close and reopen step. No personal access token is used (Rule 73).

Rotating: replace the service token in Doppler (`gha-release-please-ebwiki`) and update `DOPPLER_TOKEN_RELEASE`. The App key is rotated in the Factory App's Doppler entry (`grandkru/prd`), and this project reads it by reference.

Release notes entries for `refactor`, `docs`, `test`, `ci` and `chore` are hidden on purpose. If a change matters to readers, use a type that shows.
