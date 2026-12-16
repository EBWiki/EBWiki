# frozen_string_literal: true

# Specs under spec/db run real migrations that drop and re-add columns
# (ReweightCasesTsvForSearch rewrites cases.tsv). Postgres then rejects any
# prepared statement that selected the old row shape with
# "cached plan must not change result type". Rails only retries that error
# outside a transaction, so the next spec that loads a Case inside one
# (user.follow, a save) fails at random, depending on the seed.
#
# SchemaChangeIsolation.reset! drops the prepared statements and schema cache
# of every pooled connection (a feature spec's server thread can hold its own),
# and the column information every model holds, so the next spec starts from
# the current schema.
module SchemaChangeIsolation
  SPEC_PATH = %r{/spec/db/}

  module_function

  def reset!(pool: ActiveRecord::Base.connection_pool, models: ActiveRecord::Base.descendants)
    pool.connections.each(&:clear_cache!)
    models.each(&:reset_column_information)
  end
end

RSpec.configure do |config|
  config.define_derived_metadata(file_path: SchemaChangeIsolation::SPEC_PATH) do |metadata|
    metadata[:schema_changing] = true
  end

  # A config-level around hook wraps the spec's own around hooks, so this runs
  # after the migrations a spec re-applies in its ensure block.
  config.around(:each, :schema_changing) do |example|
    example.run
  ensure
    SchemaChangeIsolation.reset!
  end
end
