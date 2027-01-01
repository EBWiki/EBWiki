# Development

## Database migration tests

Tests under `spec/db/` can change the schema. Their shared teardown resets prepared-statement caches only on the current or idle database connections; it must not clear a connection leased by another thread.

Run the focused PostgreSQL tests with `bundle exec rspec spec/db/schema_change_isolation_spec.rb spec/db/schema_pool_teardown_spec.rb`. Use an isolated test database, never a development, staging, or production database.

## Login for a deployment (HTTP Basic auth)

Any deployment except staging can ask for a username and password with the `BASIC_AUTH_*` environment variables. It is off by default, including in development and test. See [Putting a deployment behind a login](docs/DEPLOYING.md#putting-a-deployment-behind-a-login-http-basic-auth) for the settings and a manual check.

Its tests are in `spec/lib/env_basic_auth`: `bundle exec rspec spec/lib/env_basic_auth`.

## Shared layout and fonts

The page frame is in `app/views/layouts/` (`application`, `_header`, `_footer`) and `app/assets/stylesheets/brand/layout.scss`. Public Sans is self-hosted from `app/assets/fonts/public-sans/` (license in `OFL.txt`), declared in `brand/fonts.scss` and served by Propshaft. The layout adds no settings, secrets or database changes. To roll it back, revert its commits and redeploy.

**Theme:** light Atlas (decided by Mark Nyon, Dec 31, 2026). The shared header and footer use light chrome only. There is no dark Atlas chrome variant, theme toggle, or `prefers-color-scheme` switch for navigation. See `brand/ebwiki/BRAND_SHEET.md`.

Plain `rspec` does not build the stylesheet, so run `bin/rails dartsass:build` first, and again after you change a `.scss` file. Run request specs with `bundle exec rspec spec/requests/atlas_navigation_spec.rb` and system specs with `bundle exec rspec spec/system/atlas_navigation_spec.rb`. Run the Playwright check with `bin/e2e` or `npx playwright test e2e/atlas_navigation.spec.js` while Rails is serving the app (see `docs/E2E.md`). Use an isolated test database, never a development, staging, or production database.

## Photo finder name matching

`FriendlyPhotos::CandidateSearch` keeps a picture only when `FriendlyPhotos::PersonName`
finds the first and last name, at most two words apart, in the title, the last part of
the page address or the file name of a result. A comma, `&`, `/` or "and" between them
does not count. A description alone does not count, and neither does the query or
fragment of a link. A file name such as `mug_shot.jpg` flags the picture as a booking photo.

Only the name is matched. The case's city is part of the search words but is not
checked against the result, and the date of the case is not used. A different person
with the same name passes the check, so a person still has to confirm each photo.

## Photo finder busy replies and failed searches

`FriendlyPhotos::BusyRetry` runs a Wikimedia Commons search up to three times, waiting
1 and then 3 seconds, when Commons says it is busy (HTTP 429, 502, 503 or 504, or a
"too busy" or rate limit error code). Timeouts and other errors are not retried.
`CandidateSearch#call` passes the name of each provider that failed to its block.

Run the tests with `bundle exec rspec spec/lib/friendly_photos spec/requests/friendly_photos_spec.rb spec/services/friendly_photo_review_list_spec.rb`.
