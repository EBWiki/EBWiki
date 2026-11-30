# frozen_string_literal: true

IndexCatalogEntry = Struct.new(:valid, :definition, keyword_init: true) do
  alias_method :valid?, :valid
end

# Catalog-driven cleanup for pg_search-related migrations (trigram indexes, pg_trgm).
# rubocop:disable Metrics/ModuleLength
module PgSearchMigrationSupport
  OWNED_TITLE_TRGM_INDEX_NAMES = %w[
    index_cases_on_title_trgm
    index_cases_on_title_trgm_coalesced
    index_cases_on_title_trgm_plain
  ].freeze

  PLAIN_TITLE_TRGM_DEF = /\(\s*title\s+gin_trgm_ops\s*\)/i
  COALESCED_TITLE_TRGM_DEF = /coalesce\s*\(\s*(?:cast\s*\(\s*)?\(?\s*title\b/i
  WEIGHTED_TSV_DEF = /\bsetweight\s*\(/i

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

  CASES_TSV_GENERATION_SQL = <<~SQL.squish
    SELECT pg_get_expr(d.adbin, d.adrelid)
    FROM pg_attribute a
    JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
    WHERE a.attrelid = %<table_oid>d
      AND a.attname = 'tsv'
      AND a.attgenerated = 's'
      AND NOT a.attisdropped
  SQL

  module_function

  def cases_table_oid(connection)
    connection.select_value(<<~SQL.squish)
      SELECT to_regclass(#{connection.quote('cases')})::oid
    SQL
  end

  def cases_table_schema(connection)
    connection.select_value(<<~SQL.squish)
      SELECT tn.nspname
      FROM pg_class t
      JOIN pg_namespace tn ON tn.oid = t.relnamespace
      WHERE t.oid = #{cases_table_oid(connection).to_i}
    SQL
  end

  def qualified_cases_index_name(connection, index_name)
    schema = cases_table_schema(connection)
    connection.quote_table_name("#{schema}.#{index_name}")
  end

  # rubocop:disable Metrics/MethodLength
  def index_entry_on_cases_table(connection, index_name)
    table_oid = cases_table_oid(connection)
    return unless table_oid

    schema = cases_table_schema(connection)
    row = connection.select_one(<<~SQL.squish)
      SELECT i.indisvalid,
             pg_get_indexdef(c.oid) AS indexdef
      FROM pg_class c
      JOIN pg_index i ON i.indexrelid = c.oid
      JOIN pg_namespace cn ON cn.oid = c.relnamespace
      WHERE cn.nspname = #{connection.quote(schema)}
        AND c.relname = #{connection.quote(index_name)}
        AND c.relkind = 'i'
        AND i.indrelid = #{table_oid.to_i}
    SQL
    return unless row

    IndexCatalogEntry.new(
      valid: row['indisvalid'].in?([true, 't']),
      definition: row['indexdef']
    )
  end
  # rubocop:enable Metrics/MethodLength

  def plain_title_trgm_index_def?(definition)
    return false if definition.blank?
    return false if coalesced_title_trgm_index_def?(definition)

    definition.match?(PLAIN_TITLE_TRGM_DEF)
  end

  def coalesced_title_trgm_index_def?(definition)
    return false if definition.blank?

    definition.match?(COALESCED_TITLE_TRGM_DEF)
  end

  # :weighted or :unweighted for the generated cases.tsv column, nil when it is missing.
  def cases_tsv_shape(connection)
    expression = cases_tsv_generation_expression(connection)
    return if expression.blank?

    expression.match?(WEIGHTED_TSV_DEF) ? :weighted : :unweighted
  end

  def cases_tsv_generation_expression(connection)
    table_oid = cases_table_oid(connection)
    return unless table_oid

    connection.select_value(format(CASES_TSV_GENERATION_SQL, table_oid: table_oid.to_i))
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

    plain_title_trgm_index_def?(indexdef) || coalesced_title_trgm_index_def?(indexdef)
  end

  def drop_owned_cases_gin_trgm_indexes!(migration)
    connection = migration.connection
    cases_title_trgm_index_candidates(connection).each do |row|
      drop_or_skip_owned_index!(migration, connection, row)
    end
  end

  def with_catalog_lock_timeouts(migration, &)
    migration.connection.transaction do
      migration.execute "SET LOCAL lock_timeout = '30s'"
      migration.execute "SET LOCAL statement_timeout = '1h'"
      yield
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
# rubocop:enable Metrics/ModuleLength
