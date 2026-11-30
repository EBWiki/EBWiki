# frozen_string_literal: true

# pg_search trigram conditions use coalesce(cast(title AS text), ''). The plain
# title GIN index does not match that expression; this index does.
class AddCoalescedTitleTrgmIndexForPgSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  COALESCED_TITLE_EXPR = "coalesce(cast(title AS text), ''::text)"
  COALESCED_INDEX = 'index_cases_on_title_trgm_coalesced'
  LIVE_INDEX = 'index_cases_on_title_trgm'
  PLAIN_INDEX = 'index_cases_on_title_trgm_plain'

  def up
    return if coalesced_trgm_index?(LIVE_INDEX)

    say_with_time 'Swap cases title trigram index to coalesced expression without a gap' do
      execute <<~SQL.squish
        CREATE INDEX CONCURRENTLY IF NOT EXISTS #{COALESCED_INDEX}
        ON cases USING gin (#{COALESCED_TITLE_EXPR} gin_trgm_ops)
      SQL

      execute "DROP INDEX CONCURRENTLY IF EXISTS #{LIVE_INDEX}"

      with_catalog_lock_timeouts do
        execute "ALTER INDEX IF EXISTS #{COALESCED_INDEX} RENAME TO #{LIVE_INDEX}"
      end
    end
  end

  def down
    return if plain_trgm_index?(LIVE_INDEX)

    say_with_time 'Restore plain title trigram index without a gap' do
      execute <<~SQL.squish
        CREATE INDEX CONCURRENTLY IF NOT EXISTS #{PLAIN_INDEX}
        ON cases USING gin (title gin_trgm_ops)
      SQL

      execute "DROP INDEX CONCURRENTLY IF EXISTS #{LIVE_INDEX}"

      with_catalog_lock_timeouts do
        execute "ALTER INDEX IF EXISTS #{PLAIN_INDEX} RENAME TO #{LIVE_INDEX}"
      end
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

  def coalesced_trgm_index?(index_name)
    index_defs(index_name).any? { |definition| definition.include?('coalesce') }
  end

  def plain_trgm_index?(index_name)
    index_defs(index_name).any? do |definition|
      definition.match?(/\btitle\b/) && !definition.include?('coalesce')
    end
  end

  def index_defs(index_name)
    connection.select_values(<<~SQL.squish)
      SELECT indexdef
      FROM pg_indexes
      WHERE schemaname = 'public'
        AND tablename = 'cases'
        AND indexname = '#{index_name}'
    SQL
  end
end
