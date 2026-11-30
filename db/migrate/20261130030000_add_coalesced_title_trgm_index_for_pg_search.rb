# frozen_string_literal: true

require Rails.root.join('lib/pg_search_migration_support')

# pg_search trigram conditions use coalesce(cast(title AS text), ''). The plain
# title GIN index does not match that expression; this index does.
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

  def index_entry(index_name)
    PgSearchMigrationSupport.index_entry_on_cases_table(connection, index_name)
  end

  def live_coalesced_and_valid?
    entry = index_entry(LIVE_INDEX)
    entry&.valid? && PgSearchMigrationSupport.coalesced_title_trgm_index_def?(entry.definition)
  end

  def live_plain_and_valid?
    entry = index_entry(LIVE_INDEX)
    entry&.valid? && PgSearchMigrationSupport.plain_title_trgm_index_def?(entry.definition)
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

  # rubocop:disable Metrics/MethodLength
  def remove_live_index_blocking_promotion!(target_shape)
    entry = index_entry(LIVE_INDEX)
    return unless entry

    keep_live = case target_shape
                when :coalesced
                  entry.valid? &&
                  PgSearchMigrationSupport.coalesced_title_trgm_index_def?(entry.definition)
                when :plain
                  entry.valid? &&
                  PgSearchMigrationSupport.plain_title_trgm_index_def?(entry.definition)
                end
    return if keep_live

    execute "DROP INDEX CONCURRENTLY #{quote_index(LIVE_INDEX)}"
  end
  # rubocop:enable Metrics/MethodLength

  def promote_temp_index!(from_name, to_name)
    return if live_index_matches_after_promotion?(from_name, to_name)

    temp = index_entry(from_name)
    raise "Expected valid #{from_name} before rename" unless temp&.valid?

    PgSearchMigrationSupport.with_catalog_lock_timeouts(self) do
      rename_to = connection.quote_table_name(to_name)
      execute "ALTER INDEX #{quote_index(from_name)} RENAME TO #{rename_to}"
    end
  end

  def live_index_matches_after_promotion?(from_name, to_name)
    live = index_entry(to_name)
    return false unless live&.valid?

    from = index_entry(from_name)
    !from # renamed already: only live remains
  end

  def quote_index(name)
    PgSearchMigrationSupport.qualified_cases_index_name(connection, name)
  end
end
