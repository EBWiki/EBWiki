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

The name check decides which results are listed. A second check, described below,
decides which of them are marked as matching the case.

## Photo finder place and year matching

`FriendlyPhotos::CaseMatch` marks a listed result "name, place and year match" when
one copy of it names the person, gives the case's city or state, and gives the year
of the case date. Every other listed result is marked "name only, not confirmed".
Matches are listed first, and booking photos stay flagged and after the other photos.
The mark is information for the person reviewing the list. It does not block or
allow attaching a photo.

The check reads the title and description of a result, and for Wikipedia the plain
text introduction of the page. File names and page addresses count toward the name
check above, but only words in the title, description and introduction are read
here. Openverse returns no description, so its results match only when the title
gives the place and year.

- Places and years are matched as whole words, without regard to case, accents or
  punctuation. State abbreviations such as "OH" are not read, and "St." does not
  match "Saint".
- A city or state that shares a word with the person's name is ignored, so the
  surname Jackson cannot stand in for the city of Jackson.
- A few longer names are not taken for a shorter one, such as West Virginia for
  Virginia or New York for York. Other streets, counties or towns that contain the
  city or state name still count.
- A case with no date, or with neither a city nor a state, has no matches.

A match is not proof. Another person with the same name, from the same place and
written about in the same year, would also match, so a person still has to confirm
each photo.

## Photo finder busy replies and failed searches

`FriendlyPhotos::BusyRetry` runs a Wikimedia Commons search up to three times, waiting
1 and then 3 seconds, when Commons says it is busy (HTTP 429, 502, 503 or 504, or a
"too busy" or rate limit error code). Timeouts and other errors are not retried.
`CandidateSearch#call` passes the name of each provider that failed to its block.

Run the tests with `bundle exec rspec spec/lib/friendly_photos spec/requests/friendly_photos_spec.rb spec/services/friendly_photo_review_list_spec.rb`.
