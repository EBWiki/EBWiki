# EBWiki brand sheet

Source of truth for color tokens is `palette.json`. Compiled CSS variables live in `app/assets/stylesheets/brand/tokens.css` and `tokens.scss`.

## Theme

**Theme:** light Atlas blue (decided by Mark Nyon, January 1, 2027; specification at `https://ebwiki-lf-atlas.grandkru.com/design/spec`).

The shared site header and footer use the light Atlas chrome (`color-atlas-chrome`, same value as the page canvas `#F7F9FC`). There is no dark Atlas chrome variant, no theme toggle, and the layout does not follow `prefers-color-scheme`. The whole site is light: there are no dark bands or black bars.

Atlas Blue (`#234B82`) carries primary buttons, focus rings, and framing. Inline links use Blue Link (`#2B5694`). Body text uses Ink Primary (`#141D2B`). Cards and inputs sit on paper white (`#FFFFFF`) over the cool canvas.

Sample-only preview pieces are **not** part of the Rails product: the single Status pill, the “Where it stands” milestone timeline, and the case outcome status badge colors on the preview spec page. EBWiki shows Key Facts plus real Overview, Legal action, and Community sections when content exists.

## Type

Every page on the shared layout uses one family, self-hosted Public Sans (`app/assets/fonts/public-sans/`). Emails and admin pages are not restyled.

## Contrast

Run `python3 brand/ebwiki/tools/contrast_matrix.py brand/ebwiki/palette.json` and confirm Atlas chrome pairs meet WCAG 2.2 AA (4.5:1 for normal text). Pairings in `palette.json` follow the Atlas specification sheet contrast notes.