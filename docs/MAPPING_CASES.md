# EBWiki case map

## What it does

`/maps` shows every case that has a location as a pin on a map of the United States. The first
view fits the 48 contiguous states to the screen, so a phone sees both coasts. Pins
that sit close together are grouped into a numbered cluster, which splits apart as you zoom
in. Clicking a pin opens a popup with the case title, the city and a link to the case page.

A case page shows a small map with one pin when the case has a location, and no map when it
does not.

`/maps/:id` has no page of its own. Older links to it show the full map.

## Why Leaflet and OpenStreetMap

EBWiki used Google Maps through the Gmaps4Rails gem until that gem stopped being maintained,
then the HERE JavaScript SDK, which needed a paid API key. The map now uses
[Leaflet](https://leafletjs.com) with the
[Leaflet.markercluster](https://github.com/Leaflet/Leaflet.markercluster) plugin and
OpenStreetMap tiles. All three are free and open source and need no API key. Leaflet and
Leaflet.markercluster are vendored into the app, so the page loads no script from a third-party
host. By default, the tile images come from OpenStreetMap's own tile server.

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
  its credit and the marker image paths into data attributes. `MapsHelper#case_location_pin`
  returns the one pin for a case page, or nil when the case has no location.
- `app/views/maps/_case_location.html.erb` draws the small one-pin map on a case page. It
  renders nothing, and loads no map script or stylesheet, when the case has no location.
- `app/views/maps/index.html.erb` writes the pins into a
  `<script type="application/json" data-case-map-pins>` block, escaped with `json_escape`
  so a case title cannot close the script tag.
- `app/views/maps/_assets.html.erb` adds the map's script and stylesheet to the page head
  through `content_for :head`. Pages without a map load neither.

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
- A pin opened with Enter moves keyboard focus to the case link in its popup. Escape closes
  the popup, and focus goes back to the pin when the popup closes while focus is still in it.
  This follows the WAI-ARIA dialog pattern, linked from `KeyboardPopupFocus` in the script.
- `lib/assets/stylesheets/case_map.css` bundles the Leaflet styles and points Leaflet's
  image rules at the fingerprinted images.
- The vendored files and their licences are in `vendor/assets/*/leaflet`. See
  `vendor/assets/javascripts/leaflet/README.md` for versions and how to upgrade.

## Tile server

The map loads tiles from `https://tile.openstreetmap.org/{z}/{x}/{y}.png` and shows
"© OpenStreetMap contributors" linked to the copyright page, as the
[OpenStreetMap tile policy](https://operations.osmfoundation.org/policies/tiles/) asks. Both
are the defaults in `Maps::TileLayerSettings` (`app/services/maps/tile_layer_settings.rb`).
That server is run by volunteers for light use. If traffic grows, point the map at another
provider with two environment settings; no code change is needed:

| Setting | What it does |
| --- | --- |
| `CASE_MAP_TILE_URL` | The tile template, for example `https://tiles.example.com/{z}/{x}/{y}.png`. Unset or blank means OpenStreetMap. |
| `CASE_MAP_TILE_ATTRIBUTION` | The credit shown in the map's corner, rendered by Leaflet as trusted HTML. Only set by operators with deployment access, and only to trusted credit markup. Used only for tiles from a host that isn't OpenStreetMap's: with OpenStreetMap's tiles, its own credit and copyright link always show. Unset means OpenStreetMap's credit. |

**Do not put a confidential key in `CASE_MAP_TILE_URL`.** The address shows in the page's
source and in the tile requests every visitor's browser makes. If the provider needs a token in
the address, use only a token the provider makes to be seen in a browser, and restrict it in the
provider's settings, for example to this site's address.

OpenStreetMap's tiles means a host of `openstreetmap.org` or one of its subdomains, with or
without a trailing dot. A name that only resembles it, such as `notopenstreetmap.org`, counts
as another provider.

`CASE_MAP_TILE_URL` must be an `https://` template. The template is checked the way a
browser reads it, so that a setting that passes sends its tile requests to the host written in
it and doesn't break the map at some zoom levels. Only the address in the setting is checked: if
the provider redirects a tile request somewhere else, the browser follows it and the map keeps
the provider's credit, so use a provider you trust not to do that. It is refused when it:

- doesn't start with `https://` (so `http://`, `//` and paths on this site are refused), or puts
  a user name or password before the host;
- has spaces, tabs, newlines, control characters, a backslash or `#`;
- is missing `{z}`, `{x}` or `{y}`, or uses a placeholder Leaflet can't fill
  (Leaflet fills `{z}`, `{x}`, `{y}`, `{-y}`, `{s}` and `{r}`);
- has a port browsers refuse (0, above 65535, or a blocked one such as 25 or 6000), or an empty
  or placeholder port instead of a fixed number;
- has a host a browser wouldn't accept as written. Allowed: a plain domain, an IPv4 address or a
  bracketed IPv6 address. Refused: percent-encoded hosts and `xn--` labels;
- has `{s}`, `{z}`, `{x}`, `{y}` or `{-y}` in the host (`{s}` is fine in the path or query);
- reaches a different host, or no host, once its placeholders are filled (with `{r}` both empty
  and `@2x`).

The classes that do these checks are `Maps::TileTemplateExpansion` (the template filled in with
sample tile numbers), `Maps::TileTemplateAuthority` (host and port of a
template), `Maps::BrowserHost` and `Maps::BrowserPorts`, all in `app/services/maps/`. A tile URL
or credit holding broken text (bytes that aren't valid UTF-8) is refused too. A refused
setting is logged as a warning and reported through `Rails.error`, and the map falls back to
OpenStreetMap, so a bad setting never breaks the pages that show a map. The warning and the
report name the check that failed and never repeat the setting.

A paid tile provider is a spending decision for Mark.

The OpenStreetMap policy forbids automated clients from loading its tiles, so tests never call
it. The browser tests replace the tile settings with a local stub (`spec/support/case_map_tile_stub.rb`),
because the setting itself only takes `https://` addresses.

## Tests

| Level | Where | What it covers |
| --- | --- | --- |
| Unit (Ruby) | `spec/services/maps/` | Pin building, range checks, caching, and the tile settings: every refused template, the OpenStreetMap credit rule and the fallback |
| Unit (JavaScript) | `spec/javascript/case_map.test.js` | Pin parsing, popup escaping, map drawing and popup keyboard focus with a fake Leaflet |
| Helper and view | `spec/helpers/maps_helper_spec.rb`, `spec/views/maps/` | Data attributes and embedded JSON |
| Request | `spec/requests/maps_spec.rb` | `/maps`, `/maps/:id`, case pages with and without a location, no map assets on the home page, a hostile title |
| End to end | `spec/system/case_map_spec.rb` | Headless Chrome draws tiles, markers and popups, keeps one world, moves keyboard focus, shows no script errors in the console, draws the one-pin map on a located case page and no map on a case page without a location; screenshots of `/maps`, a popup and both case pages go to `tmp/screenshots` |

Run them with:

```sh
bin/rails dartsass:build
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
5. On that case page, a small map below the city and date shows one pin at the case's
   location. With the pointer over that map, turn the mouse wheel: the page scrolls and the
   map does not zoom. The + and − buttons still zoom it. On a phone, tablet or touch laptop, swipe up
   starting on the map: the page scrolls and the map does not move.
6. Open a case that has no location (find one in the console with
   `Case.where(latitude: nil).first`). It shows no map, and the page source has no
   `case_map` script or stylesheet.
7. Open the home page. The page source has no `case_map` script or stylesheet.
8. Open `/maps/1`. The full map appears, not an error page.
9. Narrow the browser to phone width and reload. The map fills the width, the page does not
   scroll sideways, and the first view shows both coasts.
10. Zoom all the way out. The world shows once, with grey on either side, and never a second
    copy. Drag it sideways; it stops at the world's edge and the pins stay on their cities.
11. Press Tab until a single pin has focus, then press Enter. The popup opens with focus on the
    case title. Press Escape. The popup closes and focus is back on the pin.
11. Tile provider (on staging, after a deploy): set `CASE_MAP_TILE_URL` to another provider's
    `https://` template and `CASE_MAP_TILE_ATTRIBUTION` to its credit, redeploy and open
    `/maps`. That provider's tiles and credit show. Set `CASE_MAP_TILE_URL` to
    `http://tiles.example/{z}/{x}/{y}.png` and redeploy: the map still loads, with OpenStreetMap
    tiles and credit, and the log has a "CASE_MAP_TILE_URL ignored" warning. Unset both settings
    afterwards.
