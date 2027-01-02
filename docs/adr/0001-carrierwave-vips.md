# ADR 0001: CarrierWave 3 with libvips for case avatars

## Status

Accepted (pending merge).

## Context

Case photos use CarrierWave with four resized versions (`large_avatar`, `medium_avatar`,
`small_avatar`, `thumb`). CarrierWave 2.2.x and `image_processing` 1.x carry fixable
HIGH and CRITICAL advisories. The unmaintained `carrierwave-imageoptimizer` gem blocks
CarrierWave 3.

## Decision

Upgrade to CarrierWave 3.1+, `image_processing` 2.x, and `ruby-vips`. Replace
`carrierwave-imageoptimizer` with libvips `resize_to_fill` plus `saver(strip: true,
quality: 85)` in one step on each version. Animated GIFs still resize with ImageMagick
so all frames keep moving. PNG text chunks are stripped on libvips 8.15 via
`AvatarVipsProcessing`. Allowed upload types stay JPG, JPEG, GIF and PNG only (stricter
than the ignored `extension_white_list` on CarrierWave 2, which let other types through).

Install `libvips` and ImageMagick in the Docker Hub and Railway images (`libvips42`
runtime only; no `libvips-dev` in production images).

## Consequences

- Upload specs assert all four versions and their pixel dimensions.
- Operators need libvips available where uploads are processed (CI, containers, dev).
- Docker publish scanning (#4746) should merge after this change so the image scan
  needs no waivers for CarrierWave or `image_processing`.