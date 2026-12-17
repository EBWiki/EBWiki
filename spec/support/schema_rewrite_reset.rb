# frozen_string_literal: true

# The specs under spec/db run real migrations. Rewriting cases.tsv drops and
# re-adds that column, which moves it after the columns added since. Cached
# query plans for `SELECT cases.*` then no longer match, and the next example
# that loads a case fails with "cached plan must not change result type".
# Clear those caches once each migration spec has put the schema back.
RSpec.configure do |config|
  config.around(:each, file_path: %r{/spec/db/}) do |example|
    example.run
  ensure
    ActiveRecord::Base.connection_pool.connections.each(&:clear_cache!)
    Case.reset_column_information
  end
end
