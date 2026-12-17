# EBWiki case map

## What it does

`/maps` shows every case that has a location as a pin on a map of the United States. The first
view fits the 48 contiguous states to the screen, so a phone sees both coasts. Pins
that sit close together are grouped into a numbered cluster, which splits apart as you zoom
in. Clicking a pin opens a popup with the case title, the city and a link to the case page.

`/maps/:id` has no page of its own. Older links to it show the full map.

## Why Leaflet and OpenStreetMap

EBWiki used Google Maps through the Gmaps4Rails gem until that gem stopped being maintained,
then the HERE JavaScript SDK, which needed a paid API key. The map now uses
[Leaflet](https://leafletjs.com) with the
[Leaflet.markercluster](https://github.com/Leaflet/Leaflet.markercluster) plugin and
OpenStreetMap tiles. All three are free and open source and need no API key. Leaflet and
Leaflet.markercluster are vendored into the app, so the page loads no script from a third-party
host. The tile images come from the tile server set by `CASE_MAP_TILE_URL`, which is
OpenStreetMap's own server by default.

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
- `Maps::TileLayerSettings` (`app/services/maps/tile_layer_settings.rb`) says where tiles
  come from and what credit the map shows. It refuses `http://` URLs, URLs with spaces,
  backslashes or control characters, URLs with `#` (browsers never send what follows it, so
  every tile would be the same image), URLs without `{z}`, `{x}` and `{y}`, and URLs with any
  placeholder Leaflet cannot fill (only `{z}`, `{x}`, `{y}`, `{-y}`, `{s}` and `{r}` are
  allowed). It also fills in sample tile numbers and refuses the URL unless the result is an
  https address with a host, no user name or password and a port from 1 to 65535 that browsers
  do not block (ports such as 25 and 6000 are refused; the list is in `Maps::BrowserPorts`,
  `app/services/maps/browser_ports.rb`). The host must be one a browser accepts as written
  (`Maps::BrowserHost`, `app/services/maps/browser_host.rb`): a domain of ASCII letters, digits,
  hyphens and underscores with no `xn--` label, an IPv4 address the URL standard allows, or an
  IPv6 address in brackets. So `192.168.1.256`, `tiles.256`, a percent-encoded host such as
  `tiles.%32%35%36`, and a bracketed future address format such as `[v1.example]` are refused.
  Internationalized domain names are refused too, since Ruby cannot check their encoding the
  way browsers do. A port must be
  a fixed number, since a placeholder there, as in `:6553{z}`, could pass the sample and still
  leave that range at other zooms. For the same reason `{z}`, `{x}`, `{y}` and `{-y}` must stay
  out of the host, as in `https://[2001:db8::{x}]/...`; `{s}` is allowed there.
  `Maps::TileTemplateAuthority` (`app/services/maps/tile_template_authority.rb`) reads the host
  and port for these two checks. It does this
  twice, with `{r}` empty and with `{r}` as `@2x` (what Leaflet uses on high-density screens),
  and both must reach the same host. A path on this site must still be a path on this site
  both ways, so `/{r}/...`, which becomes `//...` on an ordinary screen, is refused. Pages use
  `from_env_or_default`, which logs and reports a refused setting and falls back to
  OpenStreetMap, so a bad setting never takes the map page down.
- `MapsController#index` puts the pins in `@case_pins`. `MapsHelper` turns the tile settings
  and the marker image paths into data attributes.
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
  `data-marker-count`.
- `lib/assets/stylesheets/case_map.scss` bundles the Leaflet styles and points Leaflet's
  image rules at the fingerprinted images.
- The vendored files and their licences are in `vendor/assets/*/leaflet`. See
  `vendor/assets/javascripts/leaflet/README.md` for versions and how to upgrade.

## Tile server

By default the map loads tiles from `https://tile.openstreetmap.org/{z}/{x}/{y}.png` and
shows "© OpenStreetMap contributors" linked to the copyright page, as the
[OpenStreetMap tile policy](https://operations.osmfoundation.org/policies/tiles/) asks.
That server is run by volunteers for light use. If traffic grows, point the map at another
provider with two environment variables:

| Variable | Meaning |
| --- | --- |
| `CASE_MAP_TILE_URL` | Tile URL template. Must start with `https://` or `/`, contain `{z}`, `{x}` and `{y}`, use no other placeholders than `{-y}`, `{s}` and `{r}`, and have no `#`, spaces, backslashes or control characters. A port, if given, must be a fixed number, and `{z}`, `{x}`, `{y}` and `{-y}` must not appear in the host. A value that fails these checks is logged and replaced with OpenStreetMap. |
| `CASE_MAP_TILE_ATTRIBUTION` | HTML credit shown in the map corner. Defaults to the OpenStreetMap credit. |

The policy forbids automated clients from loading its tiles, so tests never call it.

## Tests

| Level | Where | What it covers |
| --- | --- | --- |
| Unit (Ruby) | `spec/services/maps/` | Pin building, range checks, caching, tile URL rules |
| Unit (JavaScript) | `spec/javascript/case_map.test.js` | Pin parsing, popup escaping, map drawing with a fake Leaflet |
| Helper and view | `spec/helpers/maps_helper_spec.rb`, `spec/views/maps/` | Data attributes and embedded JSON |
| Request | `spec/requests/maps_spec.rb` | `/maps`, `/maps/:id`, a bad tile setting, no map assets on other pages, a hostile title |
| End to end | `spec/system/case_map_spec.rb` | Headless Chrome draws tiles, markers and popups; screenshots go to `tmp/screenshots` |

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

## Manual test steps

Use a browser on staging (sign in with the staging basic auth when asked) or on a local
server.

1. Open `/maps`. Map tiles of the United States appear within a few seconds, and the corner
   shows "© OpenStreetMap contributors".
2. Look for numbered clusters. Zoom in on one; it splits into smaller clusters and then
   single pins.
3. Click a single pin. A popup shows the case title as a link and the city under it.
4. Click the title in the popup. The case page opens.
5. On that case page, the page source has no `case_map` script or stylesheet.
6. Open the home page. The page source has no `case_map` script or stylesheet.
7. Open `/maps/1`. The full map appears, not an error page.
8. Narrow the browser to phone width and reload. The map fills the width, the page does not
   scroll sideways, and the first view shows both coasts.
