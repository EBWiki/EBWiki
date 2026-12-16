# frozen_string_literal: true

# Specs under spec/db run real migrations that drop and re-add cases.tsv.
# Re-adding the column moves it to the end of the table, so a statement such as
# `SELECT "cases".* FROM "cases" WHERE ...` that was prepared before the rewrite
# now returns its columns in a different order. Postgres refuses to reuse that
# plan ("cached plan must not change result type"). Outside a transaction Rails
# retries the query, but inside one it raises
# ActiveRecord::PreparedStatementCacheExpired, so whichever later example first
# saves a record that touches cases fails.
module SchemaRewriteCacheReset
  module_function

  def reset!(pool = ActiveRecord::Base.connection_pool)
    pool.connections.each(&:clear_cache!)
    ActiveRecord::Base.descendants.reject(&:abstract_class?).each(&:reset_column_information)
  end
end

RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/spec/db/}) do |metadata|
    metadata[:schema_rewrite] = true
  end

  # A config-level around hook wraps the around hooks inside the spec files,
  # so this runs after their `ensure` blocks have restored the migrations.
  config.around(:each, :schema_rewrite) do |example|
    example.run
  ensure
    SchemaRewriteCacheReset.reset!
  end
end
