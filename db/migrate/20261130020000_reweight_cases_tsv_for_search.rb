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
    drop_owned_title_trgm_indexes_concurrently

    rewrite_tsv_column(WEIGHTED_TSV_SQL) unless tsv_shape?(:weighted)

    ensure_cases_tsv_gin_index
    ensure_plain_title_trgm_index
  end

  def down
    drop_owned_title_trgm_indexes_concurrently

    rewrite_tsv_column(UNWEIGHTED_TSV_SQL) unless tsv_shape?(:unweighted)

    ensure_cases_tsv_gin_index
  end

  private

  # A retry after a canceled concurrent index build must not rewrite cases.tsv
  # (an ACCESS EXCLUSIVE heap rewrite) when the column already has the target shape.
  def tsv_shape?(shape)
    PgSearchMigrationSupport.cases_tsv_shape(connection) == shape
  end

  def drop_owned_title_trgm_indexes_concurrently
    PgSearchMigrationSupport.drop_owned_cases_gin_trgm_indexes!(self)
  end

  def ensure_cases_tsv_gin_index
    drop_invalid_tsv_index_concurrently

    add_index :cases, :tsv,
              using: :gin,
              name: 'index_cases_on_tsv',
              algorithm: :concurrently,
              if_not_exists: true
  end

  # A canceled CREATE INDEX CONCURRENTLY leaves an invalid index under the same
  # name. Skipping the column rewrite no longer drops it, and if_not_exists would
  # keep it, so drop it here and let add_index build a usable one.
  def drop_invalid_tsv_index_concurrently
    index_name = 'index_cases_on_tsv'
    entry = PgSearchMigrationSupport.index_entry_on_cases_table(connection, index_name)
    return if entry.nil? || entry.valid?

    qualified = PgSearchMigrationSupport.qualified_cases_index_name(connection, index_name)
    execute "DROP INDEX CONCURRENTLY #{qualified}"
  end

  def ensure_plain_title_trgm_index
    execute <<~SQL.squish
      CREATE INDEX CONCURRENTLY IF NOT EXISTS index_cases_on_title_trgm
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def rewrite_tsv_column(generation_sql)
    say_with_time 'Rewrite cases.tsv (ACCESS EXCLUSIVE during ALTER TABLE only)' do
      PgSearchMigrationSupport.with_catalog_lock_timeouts(self) do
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
