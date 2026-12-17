# EBWiki case map

## What it does

`/maps` shows every case that has a location as a pin on a map of the United States. The first
view fits the 48 contiguous states to the screen, so a phone sees both coasts. Pins
that sit close together are grouped into a numbered cluster, which splits apart as you zoom
in. Clicking a pin opens a popup with the case title, the city and a link to the case page.

`/maps/:id` has no page of its own. Older links to it show the full map.

A case page whose case has a location shows a small map with that one pin, under the case
title. The mouse wheel scrolls the page over it instead of zooming the map; the zoom buttons
still work. A case page without a location shows no map and loads no map script or stylesheet.

## Why Leaflet and OpenStreetMap

EBWiki used Google Maps through the Gmaps4Rails gem until that gem stopped being maintained,
then the HERE JavaScript SDK, which needed a paid API key. The map now uses
[Leaflet](https://leafletjs.com) with the
[Leaflet.markercluster](https://github.com/Leaflet/Leaflet.markercluster) plugin and
OpenStreetMap tiles. All three are free and open source and need no API key. Leaflet and
Leaflet.markercluster are vendored into the app, so the page loads no script from a third-party
host. The tile images come from OpenStreetMap's own tile server.

## How the parts fit together

### Server side

- `Maps::CasePin` (`app/services/maps/case_pin.rb`) is one case as the map sees it:
  latitude, longitude, title, city and the path to the case page. `CasePin.for_case`
  returns nil for a case without usable coordinates.
- `Maps::CasePinSource` (`app/services/maps/case_pin_source.rb`) builds a pin for every case
  in `Case.with_location` (or a scope passed in, read through a subquery so its order and
  limit are kept) and caches the list for 12 hours under a key that starts with
  `maps/case_pins/v1/` and ends with a digest of the scope's SQL, so a source given a narrower
  scope never shares pins with the full map. Bump the version in the key when the pin shape
  changes. Removing a case, or changing its title, slug, city or coordinates, retires that
  cache straight away (a commit callback on `Case`), so a removed case drops off the
  map at once. Each save that touches one of those fields registers the expiry on the
  transaction it ran in, so a title change followed by another save in the same transaction
  still retires the cache, and a nested savepoint that rolls back drops only its own changes.
  If the cache cannot be written when the expiry runs, for example a full or read-only file
  cache, the error is reported through `Rails.error` and the saved change still succeeds; the
  fingerprint check below removes the stale pins within a minute.
  The payload is stored with the generation number it was built for, and `expire` moves the
  generation on. A read serves the stored pins only when their generation is current, so a
  request that read the cases just before an edit cannot bring the old pins back. The pins
  are also stored with a fingerprint of the cases (an MD5 digest the database computes over
  every case's id, slug, title, city and coordinates, written as one JSON array per case), and a read rebuilds when the database no
  longer matches it. A rebuild reads the pins and their fingerprint rows in one query, so the
  stored fingerprint always describes exactly the stored pins. So a removed or edited case
  leaves the map even if the callback never ran, for example after a crash between the commit
  and the expiry, or when an older build without the callback made the change. The
  fingerprint reads every located case, so after a read checks it, reads in the next minute
  trust the stored pins without checking again. A change made through the callback still
  shows at once, since it moves the generation on; only a change that skipped the callback
  can wait up to a minute. A check renews only its own time, not the payload's 12-hour
  lifetime, so pins are rebuilt 12 hours after they were built however often they are read.
  A check is stamped with the time its read began, so the minute counts from what the database
  showed. A read leaves the cache alone when the pins' lifetime ran out during its check, or
  when another read already stored a later check of the same generation, so a slow check
  cannot put back a case that a later read removed. Rails gives each request its own copy of
  the cache keys it has read from Redis, which would repeat the request's first read, so the
  source reads past that copy (`Maps::SharedCache`, `app/services/maps/shared_cache.rb`) and sees what other requests
  stored since. There is one
  payload key, so retired payloads are overwritten rather than left behind in a file cache.
  Every cache write is best effort: when the cache refuses one, for example a full or read-only
  file cache, the error is reported through `Rails.error` and the map is drawn from the
  database instead of failing.
- `MapsController#index` puts the pins in `@case_pins`. `MapsHelper` turns the tile server,
  its credit and the marker image paths into data attributes.
- `app/views/maps/index.html.erb` writes the pins into a
  `<script type="application/json" data-case-map-pins>` block, escaped with `json_escape`
  so a case title cannot close the script tag.
- `app/views/maps/_assets.html.erb` adds the map's script and stylesheet to the page head
  through `content_for :head`. Pages without a map load neither.
- `app/views/maps/_case_location.html.erb` draws the one-pin map on case pages, rendered from
  `app/views/cases/show.html.erb`. `MapsHelper#case_location_pin` returns the case's pin, or
  nil when it has no location, in which case the partial renders nothing and loads no assets.
  The pin goes into the container's `data-case-pin` attribute as JSON; Rails escapes it as an
  attribute value.

### Browser side

- `lib/assets/javascripts/case_map.js` is the bundle: Leaflet, the cluster plugin and
  `case_map/case_map.js`.
- `lib/assets/javascripts/case_map/case_map.js` reads the data attributes and the pin JSON,
  checks every pin, builds popups from DOM text nodes (never from HTML strings) and draws the
  maps. When a map is drawn, its container gets `data-case-map-state="ready"` and
  `data-marker-count`, and the Leaflet map is kept in `EBWiki.CaseMap.maps`. Leaflet would
  repeat the tiles east and west of the first world but not the markers, so the map shows
  one world: `maxBounds` stops panning at its edges and the tile layer's `noWrap` draws it
  once, even zoomed all the way out.
- `CaseLocationView` draws the one-pin map on a case page, centred on the pin at zoom 11,
  with `scrollWheelZoom: false` so the wheel scrolls the page. Its pin gets the same popup and
  keyboard handling as the pins on `/maps`. A missing or broken `data-case-pin` draws nothing.
- A pin opened with Enter moves keyboard focus to the case link in its popup. Escape closes
  the popup, and focus goes back to the pin when the popup closes while focus is still in it.
  This follows the WAI-ARIA dialog pattern, linked from `KeyboardPopupFocus` in the script.
- `lib/assets/stylesheets/case_map.scss` bundles the Leaflet styles and points Leaflet's
  image rules at the fingerprinted images.
- The vendored files and their licences are in `vendor/assets/*/leaflet`. See
  `vendor/assets/javascripts/leaflet/README.md` for versions and how to upgrade.

## Tile server

The map loads tiles from `https://tile.openstreetmap.org/{z}/{x}/{y}.png` and shows
"© OpenStreetMap contributors" linked to the copyright page, as the
[OpenStreetMap tile policy](https://operations.osmfoundation.org/policies/tiles/) asks. Both
are constants in `MapsHelper`. That server is run by volunteers for light use. Tiles from
another provider, with its own credit, are tracked in
[GKT-2295](https://linear.app/gkt/issue/GKT-2295).

The policy forbids automated clients from loading its tiles, so tests never call it. The
browser tests replace `MapsHelper::CASE_MAP_TILE_URL` with a local stub.

## Tests

| Level | Where | What it covers |
| --- | --- | --- |
| Unit (Ruby) | `spec/services/maps/` | Pin building, range checks, caching |
| Unit (JavaScript) | `spec/javascript/case_map.test.js` | Pin parsing, popup escaping, map drawing (full map and case-page map, including wheel zoom off on case pages) and popup keyboard focus with a fake Leaflet |
| Helper and view | `spec/helpers/maps_helper_spec.rb`, `spec/views/maps/` | Data attributes, embedded JSON and `case_location_pin` |
| Request | `spec/requests/maps_spec.rb` | `/maps`, `/maps/:id`, the one-pin map and its assets on a located case page, no map or assets on a case page without a location or on the home page, a hostile title |
| End to end | `spec/system/case_map_spec.rb` | Headless Chrome draws tiles, markers and popups, keeps one world, moves keyboard focus, shows no script errors in the console, draws one pin on a located case page with wheel zoom off and working zoom buttons, and leaves the map off a case page without a location; screenshots of `/maps`, a popup and both kinds of case page go to `tmp/screenshots` |

Run them with:

```sh
bundle exec rspec spec/services/maps spec/helpers/maps_helper_spec.rb spec/views/maps spec/requests/maps_spec.rb spec/system/case_map_spec.rb
node --test spec/javascript/*.test.js
```

The system specs need Chrome. `ChromeLocator` (`spec/support/chrome_locator.rb`) looks for it
on PATH and in the default macOS and Windows install folders. The specs are skipped on a
machine without it and fail in CI without it. They serve blank tiles from `/tiles` (`spec/support/case_map_tile_stub.rb`).

They run in their own Capybara driver, `CaseMapChromeDriver` (`spec/support/case_map_chrome_driver.rb`),
which starts the Chrome binary `ChromeLocator` found. That driver alone carries the fix in
`spec/support/capybara_chrome_storage_reset.rb` for Capybara 3.40.0, whose session reset sends
Chrome an origin of `*` that current Chrome rejects. No other driver is changed, and the fix
switches itself off on newer Capybara versions. The driver also tells Chrome to resolve no host
but localhost and the Capybara server's address, so the layout's CKEditor script from its CDN, or any other off-site request,
fails at once instead of stalling the specs. WebMock cannot stop requests Chrome makes itself.
Chrome keeps its console log, and `BrowserConsoleErrors` (`spec/support/browser_console_errors.rb`)
reads it for errors, leaving out those blocked off-site requests.

## Manual test steps

Use a browser on staging (sign in with the staging basic auth when asked) or on a local
server.

1. Open `/maps`. Map tiles of the United States appear within a few seconds, and the corner
   shows "© OpenStreetMap contributors".
2. Look for numbered clusters. Zoom in on one; it splits into smaller clusters and then
   single pins.
3. Click a single pin. A popup shows the case title as a link and the city under it.
4. Click the title in the popup. The case page opens.
5. On that case page, a small map under the title shows one pin on the case's city. Click the
   pin: its popup shows the case title. With the pointer over the map, turn the mouse wheel:
   the page scrolls and the map does not zoom. Click + and -: the map zooms in and out.
   Back on `/maps`, the mouse wheel still zooms the map.
6. Open a case with no location (for example one without coordinates on staging). The case
   page shows no map, and its page source has no `case_map` script or stylesheet.
7. Open the home page. The page source has no `case_map` script or stylesheet.
8. Open `/maps/1`. The full map appears, not an error page.
9. Narrow the browser to phone width and reload. The map fills the width, the page does not
   scroll sideways, and the first view shows both coasts.
10. Zoom all the way out. The world shows once, with grey on either side, and never a second
   copy. Drag it sideways; it stops at the world's edge and the pins stay on their cities.
11. Press Tab until a single pin has focus, then press Enter. The popup opens with focus on the
    case title. Press Escape. The popup closes and focus is back on the pin.
