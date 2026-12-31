# EBWiki brand sheet

Source of truth for color tokens is `palette.json`. Compiled CSS variables live in `app/assets/stylesheets/brand/tokens.css`.

## Theme

**Theme:** light Atlas (decided by Mark Nyon, Dec 31, 2026).

The shared site header and footer use the light Atlas chrome (`color-atlas-chrome`). There is no dark Atlas chrome variant, no theme toggle, and the layout does not follow `prefers-color-scheme`. The whole site is light: there are no dark bands or black bars. Links are ink and underlined, and blue is used only for outcomes.

## Type

Every page on the shared layout uses one family, self-hosted Public Sans (`app/assets/fonts/public-sans/`). Emails and admin pages are not restyled.

## Contrast

Run `python3 brand/ebwiki/tools/contrast_matrix.py brand/ebwiki/palette.json` and confirm Atlas chrome pairs meet WCAG 2.2 AA (4.5:1 for normal text).