# Development

## Database migration tests

Tests under `spec/db/` can change the schema. Their shared teardown resets prepared-statement caches only on the current or idle database connections; it must not clear a connection leased by another thread.

Run the focused PostgreSQL tests with `bundle exec rspec spec/db/schema_change_isolation_spec.rb spec/db/schema_pool_teardown_spec.rb`. Use an isolated test database, never a development, staging, or production database.

## Login for a deployment (HTTP Basic auth)

Any deployment except staging can ask for a username and password with the `BASIC_AUTH_*` environment variables. It is off by default, including in development and test. See [Putting a deployment behind a login](docs/DEPLOYING.md#putting-a-deployment-behind-a-login-http-basic-auth) for the settings and a manual check.

Its tests are in `spec/lib/env_basic_auth`: `bundle exec rspec spec/lib/env_basic_auth`.

## Stylesheets and JavaScript

Propshaft serves the asset files, `importmap-rails` loads the application JavaScript and `dartsass-rails` builds the stylesheet.

- Start the app with `bin/dev`, which runs the Rails server and a Sass watcher. The [full stack setup guide](docs/SETUP_LOCALLY_FULLSTACK.md) covers starting with `rails s` instead.
- Sass builds `app/assets/stylesheets/application.scss` into `app/assets/builds/application.css`, which is not in Git. Put a new stylesheet in `app/assets/stylesheets/` and `@import` it in `application.scss` above `brand/atlas`, which stays the last import so it wins over Bootstrap and older page styles. Point to images and fonts with `url()`: Dart Sass copies Sprockets helpers such as `font-url` and `image-url` through unchanged, and `spec/assets/stylesheet_helpers_spec.rb` fails on them.
- `app/javascript/` holds `application.js`, the Stimulus controllers and newer page scripts such as `initials_tile.js`. `vendor/javascript/` holds third-party copies and the older page scripts. Pin a new file in `config/importmap.rb` and import it in `application.js`. Files named `*_controller.js` in `app/javascript/controllers/` need neither step, because they are pinned and registered automatically. A controller runs on elements with its `data-controller` attribute.
- Do not call jQuery from a `<script>` block in a view. The import map modules run after the page is read, so `$` does not exist yet. `spec/javascript/inline_view_scripts_spec.rb` checks this.
- CKEditor, the case maps (Leaflet, which also brings its own stylesheets) and the 3D globe load through their own tags, not the import map. The globe is built with npm from `frontend/globe/`: run `bin/build_globe` (needs Node 22 or newer), because `assets:precompile` does not build it.
- `bin/rails assets:precompile` also builds the stylesheet, so a deploy needs no separate Sass step. If you run it on your own computer, stop the server, run `bin/rails assets:clobber`, then start `bin/dev` again. With `rails s`, run `bin/rails dartsass:build` before starting it.

## Shared layout and fonts

The page frame is in `app/views/layouts/` (`application`, `_header`, `_footer`) and `app/assets/stylesheets/brand/layout.scss`. Public Sans is self-hosted from `app/assets/fonts/public-sans/` (license in `OFL.txt`), declared in `brand/fonts.scss` and served by Propshaft. The static error pages in `public/` cannot use the asset pipeline, so they load a copy from `public/fonts/public-sans.woff2`. The layout adds no settings, secrets or database changes. To roll it back, revert its commits and redeploy.

**Theme:** light Atlas blue (decided by Mark Nyon, January 1, 2027). Primary actions and focus use Atlas Blue (`#234B82`), except the globe's buttons, which have a dark focus ring; inline links use `#2B5694`; the page canvas is `#F7F9FC`. The shared header and footer use that light chrome only. There is no dark Atlas chrome variant, theme toggle, or `prefers-color-scheme` switch for navigation. See `brand/ebwiki/BRAND_SHEET.md` and the specification at `https://ebwiki-lf-atlas.grandkru.com/design/spec`.

Colors and type sizes live in `app/assets/stylesheets/brand/tokens.scss`, with the same values in `tokens.css`. `brand/ebwiki/palette.json` repeats the colors. Edit all three together when a color changes. Bootstrap cannot read CSS variables, so `brand/_bootstrap_variables.scss` repeats the hex values. Page-wide element styles are in `brand/atlas.scss`, which is imported last. Home page and case list styles are in `brand/home.scss`, and every other case list reuses `cases/_case_record`. Map and search page styles are in `brand/map.scss`. The case page and its history, followers, comments and photo pages are styled in `brand/case.scss`. Sign-in, account, profile and mailbox pages are styled in `brand/account.scss`. Case, agency and organization forms and lists are styled in `brand/forms.scss`, and the written pages in `brand/pages.scss`. To check the color pairs (needs Python 3 with Pillow), run `python brand/ebwiki/tools/contrast_matrix.py brand/ebwiki/palette.json --out <folder outside the repository>`.

The header and footer go to staging before the EBWiki brand sheet is approved (decided December 30, 2026, GKT-1979), so colors and type may still change after that approval. The decision covers staging only. A live release on ebwiki.org is decided separately.

Plain `rspec` does not build the stylesheet, so run `bin/rails dartsass:build` first, and again after you change a `.scss` file. Run request specs with `bundle exec rspec spec/requests/atlas_navigation_spec.rb` and system specs with `bundle exec rspec spec/system/atlas_navigation_spec.rb`. Run the Playwright check with `bin/e2e` or `npx playwright test e2e/atlas_navigation.spec.js` while Rails is serving the app (see `docs/E2E.md`). Use an isolated test database, never a development, staging, or production database.
