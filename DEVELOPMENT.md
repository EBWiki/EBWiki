# Development

## Photo importer environment checks

The Mapping Police Violence photo import is limited to staging. Its task must refuse other environments before reading `CSV_PATH`. The direct importer preserves the original `RuntimeError` class and denial message in production.

Run the focused checks with `bundle exec rspec spec/lib/tasks/mpv_photo_import_rake_spec.rb spec/lib/mpv_photo_import/importer_spec.rb`. Use an isolated test database; these tests do not authorize a staging import.
