# Development

## Database migration tests

Tests under `spec/db/` can change the schema. Their shared teardown resets prepared-statement caches only on the current or idle database connections; it must not clear a connection leased by another thread.

Run the focused PostgreSQL tests with `bundle exec rspec spec/db/schema_change_isolation_spec.rb spec/db/schema_pool_teardown_spec.rb`. Use an isolated test database, never a development, staging, or production database.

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
