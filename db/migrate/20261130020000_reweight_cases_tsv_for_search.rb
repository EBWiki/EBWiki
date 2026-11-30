# frozen_string_literal: true

# Rewrites cases.tsv as a weighted tsvector so tsearch can use the GIN index
# while preserving title/city/body rank weights used by pg_search.
class ReweightCasesTsvForSearch < ActiveRecord::Migration[8.1]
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
    remove_index :cases, name: 'index_cases_on_tsv', if_exists: true

    execute <<~SQL.squish
      ALTER TABLE cases DROP COLUMN tsv
    SQL

    execute <<~SQL.squish
      ALTER TABLE cases
      ADD COLUMN tsv tsvector
      GENERATED ALWAYS AS (#{WEIGHTED_TSV_SQL}) STORED
    SQL

    add_index :cases, :tsv, using: :gin, name: 'index_cases_on_tsv'

    execute <<~SQL.squish
      CREATE INDEX index_cases_on_title_trgm ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def down
    execute 'DROP INDEX IF EXISTS index_cases_on_title_trgm'
    remove_index :cases, name: 'index_cases_on_tsv', if_exists: true

    execute <<~SQL.squish
      ALTER TABLE cases DROP COLUMN tsv
    SQL

    execute <<~SQL.squish
      ALTER TABLE cases
      ADD COLUMN tsv tsvector
      GENERATED ALWAYS AS (#{UNWEIGHTED_TSV_SQL}) STORED
    SQL

    add_index :cases, :tsv, using: :gin, name: 'index_cases_on_tsv'
  end
end