# Atlas blue palette (EBWiki)

Authoritative values for the Rails app are in `palette.json` and `app/assets/stylesheets/brand/tokens.scss`. The human-readable specification lives at `https://ebwiki-lf-atlas.grandkru.com/design/spec` (basic auth credentials in Doppler project `grandkru-static-sites`, config `prd`).

## Decision

Mark Nyon settled on **light Atlas blue** on January 1, 2027, for the stacked UI work ([GKT-1979](https://linear.app/gkt/issue/GKT-1979)).

## Core tokens

| Role | Token | Hex | Use |
| --- | --- | --- | --- |
| Canvas | `color-bg`, `color-atlas-chrome` | `#F7F9FC` | Page and header/footer background |
| Paper | `color-paper` | `#FFFFFF` | Cards and inputs |
| Surface muted | `color-surface` | `#EEF3F9` | Quiet panels, no-photo frame |
| Blue soft | `color-blue-soft` | `#EAF1FA` | Key facts block tint |
| Ink primary | `color-text` | `#141D2B` | Headings and body |
| Ink secondary | `color-text-secondary` | `#4A586B` | Chrome navigation and footer |
| Ink muted | `color-text-muted` | `#59677A` | Metadata |
| Blue primary | `color-action`, `color-focus` | `#234B82` | Primary buttons, focus ring |
| Blue hover | `color-action-hover` | `#1A3A66` | Hover and pressed controls |
| Blue link | `color-link` | `#2B5694` | Underlined links |
| Border | `color-rule` | `#D6DFEA` | Section rules |
| Blue border | `color-blue-border` | `#BDD0E8` | Blue-tinted surfaces |
| Input border | `color-border` | `#6E8199` | Field underlines |

## Out of scope on the Rails app

The preview spec also shows sample **status pills**, a **Where it stands** milestone timeline, and **case outcome status badge** colors. EBWiki does not ship those controls; do not add them when implementing case pages. Map legend outcome colors remain for the existing map key only.

## Contrast

Run `python3 brand/ebwiki/tools/contrast_matrix.py brand/ebwiki/palette.json` before changing pairs.