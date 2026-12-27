# Development

## Database migration tests

Tests under `spec/db/` can change the schema. Their shared teardown resets prepared-statement caches only on the current or idle database connections; it must not clear a connection leased by another thread.

Run the focused PostgreSQL tests with `bundle exec rspec spec/db/schema_change_isolation_spec.rb spec/db/schema_pool_teardown_spec.rb`. Use an isolated test database, never a development, staging, or production database.

## Photo finder name matching

`FriendlyPhotos::CandidateSearch` keeps a picture only when `FriendlyPhotos::PersonName`
finds the first and last name, at most two words apart, in the title, page address or
file name of a result. A description alone does not count.

Run the tests with `bundle exec rspec spec/lib/friendly_photos spec/requests/friendly_photos_spec.rb`.
