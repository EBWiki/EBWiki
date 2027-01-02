# ADR 0001: Case portrait object storage per environment

## Status

Proposed (staging cutover pending operator apply).

## Context

Case avatars are stored with CarrierWave under `uploads/case/avatar/<case_id>/` with four resized versions. Production historically used the public AWS S3 bucket `blackopswiki` (us-east-1). Railway staging was pointed at a non-existent placeholder bucket (`ebwiki-staging-placeholder`), so uploads and portrait URLs fail with `NoSuchBucket`.

Staging is HTTP-basic-auth protected. Portrait objects should not rely on a shared production bucket or on public object ACLs that bypass that protection.

## Decision

1. **Dedicated private Cloudflare R2 bucket per environment.** Staging gets its own bucket now (`ebwiki-staging-case-uploads` in OpenTofu). Production will get a separate bucket in a follow-up apply; production never reads staging objects and staging never points at `blackopswiki` for live writes.
2. **S3-compatible API via env-driven CarrierWave config.** Runtime uses `STORAGE_ENDPOINT`, `STORAGE_BUCKET`, `STORAGE_ACCESS_KEY_ID`, and `STORAGE_SECRET_ACCESS_KEY` (with legacy `AWS_*` / `S3_BUCKET` fallback for existing S3). R2 uses path-style URLs, region `auto`, and no per-object ACL headers.
3. **How images are shown.** Objects stay private in R2. On staging, portraits are reached through the same password-protected site (app-generated URLs that require basic auth) or through time-limited signed URLs when direct object access is required. We do not make the staging bucket public-read.
4. **Backfill source.** One-time copy from the legacy `blackopswiki` keys (read-only HTTP) into the staging bucket under identical keys, with a dry-run-first rake task and explicit flags for copy and database path fixes.

## Consequences

- **Safe OpenTofu order:** Apply `infra/staging` to create the R2 bucket and runtime token while `write_storage_doppler_secrets` remains `false` (default). Run `case_avatars:backfill` dry-run and `execute=1` copy against the new bucket using operator-supplied credentials. Only then re-apply with `write_storage_doppler_secrets = true` (or set Doppler `STORAGE_*` by hand) so Railway does not route traffic to an empty bucket before objects exist.
- Operators export `CLOUDFLARE_TOKEN_MAKER` and `CLOUDFLARE_ACCOUNT_ID` from Doppler `ebwiki/infra` (see `scripts/lib/infra-export-tf-vars.sh`) before staging plan/apply.
- Post-deploy `CASE_PORTRAIT_SAMPLE_URL` must be an **app** portrait URL on staging (basic-auth protected), not a direct R2 URL.
- Malformed avatar filenames in the database (for example cases 4385 and 4386) are reported and only corrected when a dedicated flag is passed.
- Boot logs should report the active storage bucket name (`STORAGE_BUCKET` or `S3_BUCKET`).

## Merge order with related PRs

- **[#4720](https://github.com/EBWiki/EBWiki/pull/4720)** touches the same staging OpenTofu variables and **`infra-export-tf-vars.sh`** files. Merge or rebase one PR first and reconcile the other before either lands.
- **[#4572](https://github.com/EBWiki/EBWiki/pull/4572)** adds more Ruby under **`lib/ebwiki`** as **`module Ebwiki`**. This PR loads every **`lib/ebwiki/**/*.rb`** at boot via **`00_ebwiki_lib.rb`**. Land #4572 first only if those files are renamed to **`EBWiki`** or verified to load without a **`NameError`**; otherwise merge this portrait-storage PR first and have #4572 align its module name before it reaches **`main`**.

## Alternatives considered

- **Point staging at `blackopswiki`:** Rejected. Mixes environments, inherits production ACL assumptions, and does not fix missing staging bucket credentials.
- **Keep AWS S3 for staging:** Rejected for cost and alignment with existing Cloudflare R2 OpenTofu/bootstrap patterns.

## Record copy

This ADR lives in the EBWiki repo under `docs/adr/`. The canonical decision log for Grand Kru infrastructure may also be mirrored in `mnyon-grandkru/decision_records` when operators land infra.