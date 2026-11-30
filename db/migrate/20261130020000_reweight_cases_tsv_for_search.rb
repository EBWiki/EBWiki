# frozen_string_literal: true

require Rails.root.join('lib/pg_search_migration_support')

# Rewrites cases.tsv as a weighted tsvector so tsearch can use the GIN index
# while preserving title/city/body rank weights used by pg_search.
class ReweightCasesTsvForSearch < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  WEIGHTED_TSV_SQL = <<~SQL.squish
    setweight(to_tsvector('english', coalesce(title::text, '')), 'A') ||
    setweight(to_tsvector('english', coalesce(city::text, '')), 'B') ||
    setweight(to_tsvector('english', coalesce(blurb, '')), 'C') ||
    setweight(to_tsvector('english', coalesce(overview, '')), 'C') ||
    setweight(to_tsvector('english', coalesce(summary, '')), 'D')
  SQL

  UNWEIGHTED_TSV_SQL = <<~SQL.squish
    to_tsvector('english',
      coalesce(title, '')    || ' ' ||
      coalesce(blurb, '')    || ' ' ||
      coalesce(overview, '') || ' ' ||
      coalesce(city, '')     || ' ' ||
      coalesce(summary, '')
    )
  SQL

  def up
    drop_search_indexes_concurrently

    rewrite_tsv_column(WEIGHTED_TSV_SQL)

    add_index :cases, :tsv,
              using: :gin,
              name: 'index_cases_on_tsv',
              algorithm: :concurrently,
              if_not_exists: true

    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY IF NOT EXISTS index_cases_on_title_trgm
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def down
    drop_search_indexes_concurrently

    rewrite_tsv_column(UNWEIGHTED_TSV_SQL)

    add_index :cases, :tsv,
              using: :gin,
              name: 'index_cases_on_tsv',
              algorithm: :concurrently,
              if_not_exists: true
  end

  private

  def drop_search_indexes_concurrently
    execute 'DROP INDEX CONCURRENTLY IF EXISTS index_cases_on_tsv'
    PgSearchMigrationSupport.drop_owned_cases_gin_trgm_indexes!(self)
  end

  def rewrite_tsv_column(generation_sql)
    say_with_time 'Rewrite cases.tsv (ACCESS EXCLUSIVE during ALTER TABLE only)' do
      connection.transaction do
        execute "SET LOCAL lock_timeout = '30s'"
        execute "SET LOCAL statement_timeout = '1h'"
        execute 'ALTER TABLE cases DROP COLUMN IF EXISTS tsv'
        execute <<~SQL.squish
          ALTER TABLE cases
          ADD COLUMN tsv tsvector
          GENERATED ALWAYS AS (#{generation_sql}) STORED
        SQL
      end
    end
  end
end
