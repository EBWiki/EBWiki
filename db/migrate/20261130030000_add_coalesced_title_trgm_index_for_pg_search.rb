# frozen_string_literal: true

require Rails.root.join('lib/pg_search_migration_support')

# pg_search trigram conditions use coalesce(cast(title AS text), ''). The plain
# title GIN index does not match that expression; this index does.
#
# Both directions build the target index under a temporary name, drop the live
# index only if it has the wrong shape, then rename the temporary index into
# place. Each step checks the catalog first, so a retry after an interrupted
# run picks up where it stopped.
class AddCoalescedTitleTrgmIndexForPgSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  COALESCED_TITLE_EXPR = "coalesce(cast(title AS text), ''::text)"
  COALESCED_INDEX = 'index_cases_on_title_trgm_coalesced'
  LIVE_INDEX = 'index_cases_on_title_trgm'
  PLAIN_INDEX = 'index_cases_on_title_trgm_plain'

  # For each shape: the temporary index name, the GIN column expression, and
  # the PgSearchMigrationSupport predicate that recognizes its definition.
  SHAPES = {
    coalesced: {
      temp_index: COALESCED_INDEX,
      expression: COALESCED_TITLE_EXPR,
      matcher: :coalesced_title_trgm_index_def?
    },
    plain: {
      temp_index: PLAIN_INDEX,
      expression: 'title',
      matcher: :plain_title_trgm_index_def?
    }
  }.freeze

  def up
    swap_live_index_to(
      :coalesced, 'Swap cases title trigram index to coalesced expression without a gap'
    )
  end

  def down
    swap_live_index_to(:plain, 'Restore plain title trigram index without a gap')
  end

  private

  def swap_live_index_to(shape, message)
    return if valid_with_shape?(index_entry(LIVE_INDEX), shape)

    temp_name = SHAPES.fetch(shape).fetch(:temp_index)
    say_with_time message do
      reconcile_invalid_temp_index!(temp_name)
      ensure_temp_index!(shape)
      remove_live_index_blocking_promotion!(shape)
      promote_temp_index!(temp_name)
    end
  end

  def index_entry(index_name)
    PgSearchMigrationSupport.index_entry_on_cases_table(connection, index_name)
  end

  def valid_with_shape?(entry, shape)
    return false unless entry&.valid?

    PgSearchMigrationSupport.public_send(SHAPES.fetch(shape).fetch(:matcher), entry.definition)
  end

  def reconcile_invalid_temp_index!(temp_name)
    entry = index_entry(temp_name)
    return unless entry
    return if entry.valid?

    execute "DROP INDEX CONCURRENTLY #{quote_index(temp_name)}"
  end

  def ensure_temp_index!(shape)
    config = SHAPES.fetch(shape)
    return if index_entry(config.fetch(:temp_index))&.valid?

    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY #{config.fetch(:temp_index)}
      ON cases USING gin (#{config.fetch(:expression)} gin_trgm_ops)
    SQL
  end

  def remove_live_index_blocking_promotion!(shape)
    entry = index_entry(LIVE_INDEX)
    return unless entry
    return if valid_with_shape?(entry, shape)

    execute "DROP INDEX CONCURRENTLY #{quote_index(LIVE_INDEX)}"
  end

  def promote_temp_index!(temp_name)
    return if already_promoted?(temp_name)

    temp = index_entry(temp_name)
    raise "Expected valid #{temp_name} before rename" unless temp&.valid?

    PgSearchMigrationSupport.with_catalog_lock_timeouts(self) do
      rename_to = connection.quote_table_name(LIVE_INDEX)
      execute "ALTER INDEX #{quote_index(temp_name)} RENAME TO #{rename_to}"
    end
  end

  # After a rename only the live index remains, so a valid live index with no
  # temporary index left means an earlier run already finished the swap.
  def already_promoted?(temp_name)
    return false unless index_entry(LIVE_INDEX)&.valid?

    index_entry(temp_name).nil?
  end

  def quote_index(name)
    PgSearchMigrationSupport.qualified_cases_index_name(connection, name)
  end
end
