# frozen_string_literal: true

# pg_search trigram conditions use coalesce(cast(title AS text), ''). The plain
# title GIN index does not match that expression; this index does.
class AddCoalescedTitleTrgmIndexForPgSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  COALESCED_TITLE_EXPR = "coalesce(cast(title AS text), ''::text)"

  def up
    replace_title_trgm_index(COALESCED_TITLE_EXPR)
  end

  def down
    replace_title_trgm_index('title')
  end

  private

  def replace_title_trgm_index(expression)
    execute 'DROP INDEX CONCURRENTLY IF EXISTS index_cases_on_title_trgm'
    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY IF NOT EXISTS index_cases_on_title_trgm
      ON cases USING gin (#{expression} gin_trgm_ops)
    SQL
  end
end
