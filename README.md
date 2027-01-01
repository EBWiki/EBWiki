# Light Atlas (GKT-1979)

Design check: passed at b0d4c9f. Small follow-ups are tracked separately.

A merge into main updates staging.ebwiki.org and publishes the public `ebwiki/ebwiki:latest` image.

## Start here

[Every page from one commit](top/README.md): 50 pages, each 1280 px and 360 px wide, all from [b0d4c9f](https://github.com/EBWiki/EBWiki/commit/b0d4c9fdee5180968c2f898a6ffd54a2f8b72972), the top of the stack. [All CI jobs pass on that commit](https://github.com/EBWiki/EBWiki/actions/runs/53098751103).

- Made-up records only.
- The globe pictures load the real map. The flat map and the case page map show a stand-in tile, because OpenStreetMap's tile rules do not allow automated loading.
- The picture run fails on a tap target under 44 px, sideways scroll or a broken image. It leaves out the map libraries' small credit links and does not measure inside the globe's case panel.
- Known and not changed here: the case names in the globe's case panel do nothing when pressed. The same code is on main.
- The header Search button stays light on purpose, as in the design.
- Basemap terms are not settled either way. The note is in [the map step's pull request](https://github.com/EBWiki/EBWiki/pull/4737). It is not a hold.

## The design check, finding by finding

### 1. The globe is the pale light globe, with its map loaded

| 1280 px | 360 px |
| --- | --- |
| <img src="top/globe-desktop.png" width="560"> | <img src="top/globe-360.png" width="200"> |

### 2. The home and globe buttons sit inside the frame, also with a group of cases open

| 1280 px | 360 px |
| --- | --- |
| <img src="top/globe-desktop.png" width="560"> | <img src="top/globe-360.png" width="200"> |
| <img src="top/globe-selected-desktop.png" width="560"> | <img src="top/globe-selected-360.png" width="200"> |

### 3. A signed-out visitor is not offered "Send a Message"

| 1280 px | 360 px |
| --- | --- |
| <img src="top/profile-desktop.png" width="560"> | <img src="top/profile-360.png" width="200"> |

### 4. An empty bio says "No bio yet."

| 1280 px | 360 px |
| --- | --- |
| <img src="top/profile-desktop.png" width="560"> | <img src="top/profile-360.png" width="200"> |

### 5. The newsletter is asked once

| 1280 px | 360 px |
| --- | --- |
| <img src="top/profile-edit-desktop.png" width="560"> | <img src="top/profile-edit-360.png" width="200"> |

### 6. The case photograph starts level with the name

| 1280 px | 360 px |
| --- | --- |
| <img src="top/case-desktop.png" width="560"> | <img src="top/case-360.png" width="200"> |

### Also asked for: a form error, and a case's follower list

| 1280 px | 360 px |
| --- | --- |
| <img src="top/case-new-errors-desktop.png" width="560"> | <img src="top/case-new-errors-360.png" width="200"> |
| <img src="top/case-followers-desktop.png" width="560"> | <img src="top/case-followers-360.png" width="200"> |

## Pull requests, in stack order

Each one is based on the step above it in this list; step 1 is based on main.

1. **[#4734: colors, type, links and buttons](https://github.com/EBWiki/EBWiki/pull/4734)**, ready for review ([pictures](tokens/README.md)). Adds one solid main button style, shows sign-in and save messages below the header, shows which fields cannot be changed and removes the link to a blog that does not exist.
2. **[#4735: home page](https://github.com/EBWiki/EBWiki/pull/4735)**, ready for review ([pictures](home/README.md)). Case lists have their photo slot again, signed-in readers are no longer asked to sign up and followed cases no longer promise an email.
3. **[#4736: case page](https://github.com/EBWiki/EBWiki/pull/4736)**, ready for review ([pictures](case/README.md)). Follow This Case is one button, follower pictures show a default figure, the photograph starts level with the name, case history names who added and who edited, and the Google+ link is gone.
4. **[#4737: search and map](https://github.com/EBWiki/EBWiki/pull/4737)**, ready for review ([pictures](map-search/README.md)). The globe is pale with light buttons set in from its edges, fits a 360 px phone screen, and map controls are large enough to tap.
5. **[#4738: sign-in, account and mailbox](https://github.com/EBWiki/EBWiki/pull/4738)**, ready for review ([pictures](account/README.md)). Each form has one solid button, the newsletter is asked once, an empty bio says so, and the photo picker that never saved a photo is gone.
6. **[#4739: forms, agencies and organizations](https://github.com/EBWiki/EBWiki/pull/4739)**, ready for review ([pictures](forms/README.md)). Each form has one solid button, errors name the field and say what to do, edit controls are hidden from signed-out visitors and bombing is back in the cause of death list.
7. **[#4740: written pages, error pages and footer](https://github.com/EBWiki/EBWiki/pull/4740)**, ready for review ([pictures](static/README.md)). How to help and Get involved say what each item involves, and the footer stays on one line on phones.
8. **[#4741: dates in the visitor's order](https://github.com/EBWiki/EBWiki/pull/4741)**, draft ([pictures](dates/README.md)). A visitor set to US English sees 12/31/2026 and one set to British English sees 31/12/2026. Stored dates do not change.

Step 8 stays a draft: a case form opened before release and saved after it can swap day and month. [#4740](https://github.com/EBWiki/EBWiki/pull/4740) holds steps 1 to 7: changing its base to `main` and squashing merges them at once. Merging one by one with squash runs into conflicts from step 2.

This branch holds pictures only; do not merge it.
