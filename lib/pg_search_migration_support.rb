# frozen_string_literal: true

# Catalog-driven cleanup for pg_search-related migrations (trigram indexes, pg_trgm).
module PgSearchMigrationSupport
  OWNED_TITLE_TRGM_INDEX_NAMES = %w[
    index_cases_on_title_trgm
    index_cases_on_title_trgm_coalesced
    index_cases_on_title_trgm_plain
  ].freeze

  PLAIN_TITLE_TRGM_DEF = /\(\s*title\s+gin_trgm_ops\s*\)/i
  COALESCED_TITLE_TRGM_DEF = /coalesce\s*\(\s*.*title.*\).*gin_trgm_ops/i

  TITLE_TRGM_CANDIDATES_SQL = <<~SQL.squish
    SELECT cn.nspname AS index_schema,
           c.relname AS index_name,
           pg_get_indexdef(c.oid) AS indexdef
    FROM pg_class t
    JOIN pg_namespace tn ON tn.oid = t.relnamespace
    JOIN pg_index i ON i.indrelid = t.oid
    JOIN pg_class c ON c.oid = i.indexrelid
    JOIN pg_namespace cn ON cn.oid = c.relnamespace
    WHERE t.oid = %<table_oid>d
      AND cn.nspname = tn.nspname
      AND c.relkind = 'i'
      AND pg_get_indexdef(c.oid) ILIKE '%%gin_trgm_ops%%'
    ORDER BY cn.nspname, c.relname
  SQL

  module_function

  def cases_table_oid(connection)
    connection.select_value(<<~SQL.squish)
      SELECT to_regclass(#{connection.quote('cases')})::oid
    SQL
  end

  def cases_title_trgm_index_candidates(connection)
    table_oid = cases_table_oid(connection)
    return [] unless table_oid

    connection.select_all(format(TITLE_TRGM_CANDIDATES_SQL, table_oid: table_oid.to_i)).to_a
  end

  def cases_gin_trgm_index_names(connection)
    cases_title_trgm_index_candidates(connection).pluck('index_name')
  end

  def owned_title_trgm_index?(index_name, indexdef)
    return false unless OWNED_TITLE_TRGM_INDEX_NAMES.include?(index_name)

    indexdef.match?(PLAIN_TITLE_TRGM_DEF) || indexdef.match?(COALESCED_TITLE_TRGM_DEF)
  end

  def drop_owned_cases_gin_trgm_indexes!(migration)
    connection = migration.connection
    cases_title_trgm_index_candidates(connection).each do |row|
      drop_or_skip_owned_index!(migration, connection, row)
    end
  end

  # rubocop:disable Metrics/MethodLength -- log message keeps drop vs skip explicit
  def drop_or_skip_owned_index!(migration, connection, row)
    schema = row['index_schema']
    name = row['index_name']
    indexdef = row['indexdef']
    qualified = connection.quote_table_name("#{schema}.#{name}")

    if owned_title_trgm_index?(name, indexdef)
      connection.execute("DROP INDEX CONCURRENTLY IF EXISTS #{qualified}")
    else
      migration.say(
        "Skipping cases trigram index #{qualified} (not owned by pg_search migrations)"
      )
    end
  end
  # rubocop:enable Metrics/MethodLength

  def disable_pg_trgm_extension_safely(migration)
    return unless migration.extension_enabled?('pg_trgm')

    migration.disable_extension 'pg_trgm'
  rescue ActiveRecord::StatementInvalid => e
    migration.say "Skipping disable_extension pg_trgm (#{e.message.squish})"
  end
end
