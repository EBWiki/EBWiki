# EBWiki brand sheet

Source of truth for color tokens is `palette.json`. Compiled CSS variables live in `app/assets/stylesheets/brand/tokens.css`.

## Theme

**Theme:** light Atlas blue (decided by Mark Nyon, January 1, 2027; specification at `https://ebwiki-lf-atlas.grandkru.com/design/spec`).

The shared site header and footer use the light Atlas chrome (`color-atlas-chrome`, canvas `#F7F9FC`). Atlas Blue (`#234B82`) carries primary actions and focus; inline links use `#2B5694`. There is no dark Atlas chrome variant, no theme toggle, and the layout does not follow `prefers-color-scheme`. The dark band on home and case pages (`color-header`) is only for statistics and finding blocks, not for navigation.

## Type

Atlas layout chrome uses self-hosted Public Sans (`app/assets/fonts/public-sans/`). Record and finding type on content pages continues to use Barlow families from the palette.

## Contrast

Run `python3 brand/ebwiki/tools/contrast_matrix.py brand/ebwiki/palette.json` and confirm Atlas chrome pairs meet WCAG 2.2 AA (4.5:1 for normal text).