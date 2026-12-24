# Development

## Database migration tests

Tests under `spec/db/` can change the schema. Their shared teardown resets prepared-statement caches only on the current or idle database connections; it must not clear a connection leased by another thread.

Run the focused PostgreSQL tests with `bundle exec rspec spec/db/schema_change_isolation_spec.rb spec/db/schema_pool_teardown_spec.rb`. Use an isolated test database, never a development, staging, or production database.

## Login for a deployment (HTTP Basic auth)

Any deployment except staging can ask for a username and password with the `BASIC_AUTH_*` environment variables. It is off by default, including in development and test. See [Putting a deployment behind a login](docs/DEPLOYING.md#putting-a-deployment-behind-a-login-http-basic-auth) for the settings and a manual check.

Its tests are in `spec/lib/env_basic_auth`: `bundle exec rspec spec/lib/env_basic_auth`.
