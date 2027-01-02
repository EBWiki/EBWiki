# ADR 0001: CarrierWave 3 with libvips for case avatars

## Status

Accepted as interim security fix.

## Context

Case photos use CarrierWave with four resized versions (`large_avatar`, `medium_avatar`,
`small_avatar`, `thumb`). CarrierWave 2.2.x and `image_processing` 1.x carry fixable
HIGH and CRITICAL advisories. The unmaintained `carrierwave-imageoptimizer` gem blocks
CarrierWave 3.

## Decision

Upgrade to CarrierWave 3.1+, `image_processing` 2.x, and `ruby-vips`. Replace
`carrierwave-imageoptimizer` with libvips `resize_to_fill` plus `saver(strip: true,
quality: 85)` in one step on each version. Animated GIFs still resize with ImageMagick
so all frames keep moving when Marcel confirms the upload is a true GIF. PNG text chunks
are stripped on libvips 8.15 via `AvatarVipsProcessing`. Allowed upload types stay JPG,
JPEG, GIF and PNG only (stricter than the ignored `extension_white_list` on CarrierWave
2, which let other types through).

Install `libvips` and ImageMagick in the Docker Hub and Railway images (`libvips42`
runtime only; no `libvips-dev` in production images).

## Alternatives considered

**Active Storage** is already installed with Rails 8.1 through Action Text. It supports
libvips variants, can use an S3-compatible service that works with R2, and will be needed
for full Action Text work (issue #4665). Moving case avatars there would be a larger
migration: new blobs table usage, attachment APIs, URL helpers, and a file move for every
existing portrait under `uploads/case/avatar/`.

**Shrine** would replace CarrierWave with a different plugin model and storage layout.
That is a full uploader rewrite with the same migration cost as Active Storage, without
reusing Rails’ built-in attachment stack.

**Staying on CarrierWave 2** would leave the HIGH and CRITICAL advisories in place until
a replacement ships. Patching only `image_processing` without CarrierWave 3 does not
clear the CarrierWave advisory path we care about.

**Why CarrierWave 3 now:** it closes the security advisories with the smallest change,
keeps the same stored paths, public URLs, and `cases.avatar` column, and leaves a later
storage migration starting from the same on-disk and database state.

## Consequences

- Upload specs assert all four versions and their pixel dimensions.
- Operators need libvips 8.13 or newer available where uploads are processed (CI,
  containers, dev).
- Docker publish scanning (#4746) should merge after this change so the image scan
  needs no waivers for CarrierWave or `image_processing`.

## Follow-up

Whether to migrate case avatars to Active Storage (or another approach) will be decided
in a separate ADR.