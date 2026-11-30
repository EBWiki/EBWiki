# frozen_string_literal: true

# Catalog-driven cleanup for pg_search-related migrations (trigram indexes, pg_trgm).
module PgSearchMigrationSupport
  CASES_GIN_TRGM_INDEX_NAMES_SQL = <<~SQL.squish
    SELECT c.relname
    FROM pg_class t
    JOIN pg_index i ON i.indrelid = t.oid
    JOIN pg_class c ON c.oid = i.indexrelid
    JOIN pg_namespace tn ON tn.oid = t.relnamespace
    JOIN pg_namespace cn ON cn.oid = c.relnamespace
    WHERE tn.nspname = 'public'
      AND cn.nspname = 'public'
      AND t.relname = 'cases'
      AND c.relkind = 'i'
      AND pg_get_indexdef(c.oid) ILIKE '%gin_trgm_ops%'
    ORDER BY c.relname
  SQL

  module_function

  def cases_gin_trgm_index_names(connection)
    connection.select_values(CASES_GIN_TRGM_INDEX_NAMES_SQL)
  end

  def drop_cases_gin_trgm_indexes!(connection)
    cases_gin_trgm_index_names(connection).each do |index_name|
      connection.execute(
        "DROP INDEX CONCURRENTLY IF EXISTS #{connection.quote_table_name(index_name)}"
      )
    end
  end

  def disable_pg_trgm_extension_safely(migration)
    return unless migration.extension_enabled?('pg_trgm')

    migration.disable_extension 'pg_trgm'
  rescue ActiveRecord::StatementInvalid => e
    migration.say "Skipping disable_extension pg_trgm (#{e.message.squish})"
  end
end
