# frozen_string_literal: true

IndexCatalogEntry = Struct.new(:valid, :definition, keyword_init: true) do
  alias_method :valid?, :valid
end

# pg_search trigram conditions use coalesce(cast(title AS text), ''). The plain
# title GIN index does not match that expression; this index does.
# rubocop:disable Metrics/ClassLength
class AddCoalescedTitleTrgmIndexForPgSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  COALESCED_TITLE_EXPR = "coalesce(cast(title AS text), ''::text)"
  COALESCED_INDEX = 'index_cases_on_title_trgm_coalesced'
  LIVE_INDEX = 'index_cases_on_title_trgm'
  PLAIN_INDEX = 'index_cases_on_title_trgm_plain'

  def up
    return if live_coalesced_and_valid?

    say_with_time 'Swap cases title trigram index to coalesced expression without a gap' do
      reconcile_invalid_temp_index!(COALESCED_INDEX)
      ensure_coalesced_temp_index!
      remove_live_index_blocking_promotion!(:coalesced)
      promote_temp_index!(COALESCED_INDEX, LIVE_INDEX)
    end
  end

  def down
    return if live_plain_and_valid?

    say_with_time 'Restore plain title trigram index without a gap' do
      reconcile_invalid_temp_index!(PLAIN_INDEX)
      ensure_plain_temp_index!
      remove_live_index_blocking_promotion!(:plain)
      promote_temp_index!(PLAIN_INDEX, LIVE_INDEX)
    end
  end

  private

  def with_catalog_lock_timeouts
    connection.transaction do
      execute "SET LOCAL lock_timeout = '30s'"
      execute "SET LOCAL statement_timeout = '1h'"
      yield
    end
  end

  # rubocop:disable Metrics/MethodLength
  def index_entry(index_name)
    row = connection.select_one(<<~SQL.squish)
      SELECT i.indisvalid,
             pg_get_indexdef(c.oid) AS indexdef
      FROM pg_class c
      JOIN pg_index i ON i.indexrelid = c.oid
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relname = #{connection.quote(index_name)}
        AND c.relkind = 'i'
    SQL
    return unless row

    IndexCatalogEntry.new(
      valid: row['indisvalid'].in?([true, 't']),
      definition: row['indexdef']
    )
  end
  # rubocop:enable Metrics/MethodLength

  def live_coalesced_and_valid?
    entry = index_entry(LIVE_INDEX)
    entry&.valid? && coalesced_title_index_def?(entry.definition)
  end

  def live_plain_and_valid?
    entry = index_entry(LIVE_INDEX)
    entry&.valid? && plain_title_trigram_def?(entry.definition)
  end

  def coalesced_title_index_def?(definition)
    return false if definition.blank?

    definition.match?(/coalesce\s*\(\s*.*title/i)
  end

  def plain_title_trigram_def?(definition)
    return false if definition.blank?
    return false if coalesced_title_index_def?(definition)

    definition.match?(/\(\s*title\s+gin_trgm_ops\s*\)/i)
  end

  def reconcile_invalid_temp_index!(temp_name)
    entry = index_entry(temp_name)
    return unless entry
    return if entry.valid?

    execute "DROP INDEX CONCURRENTLY #{quote_index(temp_name)}"
  end

  def ensure_coalesced_temp_index!
    entry = index_entry(COALESCED_INDEX)
    return if entry&.valid?

    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY #{COALESCED_INDEX}
      ON cases USING gin (#{COALESCED_TITLE_EXPR} gin_trgm_ops)
    SQL
  end

  def ensure_plain_temp_index!
    entry = index_entry(PLAIN_INDEX)
    return if entry&.valid?

    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY #{PLAIN_INDEX}
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def remove_live_index_blocking_promotion!(target_shape)
    entry = index_entry(LIVE_INDEX)
    return unless entry

    keep_live = case target_shape
                when :coalesced
                  entry.valid? && coalesced_title_index_def?(entry.definition)
                when :plain
                  entry.valid? && plain_title_trigram_def?(entry.definition)
                end
    return if keep_live

    execute "DROP INDEX CONCURRENTLY #{quote_index(LIVE_INDEX)}"
  end

  def promote_temp_index!(from_name, to_name)
    return if live_index_matches_after_promotion?(from_name, to_name)

    temp = index_entry(from_name)
    raise "Expected valid #{from_name} before rename" unless temp&.valid?

    with_catalog_lock_timeouts do
      execute "ALTER INDEX #{quote_index(from_name)} RENAME TO #{quote_index(to_name)}"
    end
  end

  def live_index_matches_after_promotion?(from_name, to_name)
    live = index_entry(to_name)
    return false unless live&.valid?

    from = index_entry(from_name)
    !from # renamed already: only live remains
  end

  def quote_index(name)
    connection.quote_table_name(name)
  end
end
# rubocop:enable Metrics/ClassLength
