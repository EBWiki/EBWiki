# frozen_string_literal: true

require Rails.root.join('lib/pg_search_migration_support')

class EnablePgSearchExtensions < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    enable_extension 'pg_trgm'
  end

  def down
    PgSearchMigrationSupport.drop_owned_cases_gin_trgm_indexes!(self)
    PgSearchMigrationSupport.disable_pg_trgm_extension_safely(self)
  end
end
