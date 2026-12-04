# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rails_helper'
require Rails.root.join('lib/pg_search_migration_support')
require Rails.root.join('db/migrate/20261130013000_enable_pg_search_extensions.rb')
require Rails.root.join('db/migrate/20261130020000_reweight_cases_tsv_for_search.rb')
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

OTHER_SCHEMA = 'rollback_other_schema'
UNLISTED_INDEX = 'index_custom_cases_title_trgm'

RSpec.describe 'Pg search migration rollback cleanup' do
  let(:connection) { ActiveRecord::Base.connection }
  let(:enable_extensions) { EnablePgSearchExtensions.new }
  let(:reweight_tsv) { ReweightCasesTsvForSearch.new }
  let(:coalesced_trgm) { AddCoalescedTitleTrgmIndexForPgSearch.new }
  let(:coalesced_expr) { AddCoalescedTitleTrgmIndexForPgSearch::COALESCED_TITLE_EXPR }

  def suppress_migration_messages(&)
    ActiveRecord::Migration.suppress_messages(&)
  end

  def trgm_index_names_on_cases
    PgSearchMigrationSupport.cases_gin_trgm_index_names(connection)
  end

  def index_exists?(name, schema: 'public')
    connection.select_value(<<~SQL.squish).present?
      SELECT 1
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = #{connection.quote(schema)}
        AND c.relname = #{connection.quote(name)}
        AND c.relkind = 'i'
    SQL
  end

  def create_leftover_coalesced_temp_index
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY index_cases_on_title_trgm_coalesced
      ON cases USING gin (#{coalesced_expr} gin_trgm_ops)
    SQL
  end

  def create_unlisted_title_trgm_index
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY #{UNLISTED_INDEX}
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def create_other_schema_same_named_index
    connection.execute("CREATE SCHEMA IF NOT EXISTS #{OTHER_SCHEMA}")
    connection.execute(<<~SQL.squish)
      CREATE TABLE IF NOT EXISTS #{OTHER_SCHEMA}.cases_dummy (title text)
    SQL
    connection.execute(<<~SQL.squish)
      CREATE INDEX IF NOT EXISTS index_cases_on_title_trgm
      ON #{OTHER_SCHEMA}.cases_dummy USING gin (title gin_trgm_ops)
    SQL
  end

  def drop_unlisted_and_other_schema_artifacts
    connection.execute("DROP INDEX CONCURRENTLY IF EXISTS public.#{UNLISTED_INDEX}")
    connection.execute(
      "DROP INDEX CONCURRENTLY IF EXISTS #{OTHER_SCHEMA}.index_cases_on_title_trgm"
    )
    connection.execute("DROP TABLE IF EXISTS #{OTHER_SCHEMA}.cases_dummy")
    connection.execute("DROP SCHEMA IF EXISTS #{OTHER_SCHEMA}")
  end

  def restore_search_migrations
    suppress_migration_messages do
      enable_extensions.up unless connection.extension_enabled?(:pg_trgm)
      reweight_tsv.up
      coalesced_trgm.up
    end
  end

  around do |example|
    example.run
  ensure
    drop_unlisted_and_other_schema_artifacts
    restore_search_migrations
  end

  before do
    suppress_migration_messages { enable_extensions.up }
  end

  shared_examples 'preserves unlisted and foreign-schema trigram indexes' do
    it 'keeps an unlisted title trigram index on public.cases' do
      create_leftover_coalesced_temp_index
      create_unlisted_title_trgm_index
      create_other_schema_same_named_index

      expect { suppress_migration_messages { down_step.call } }.not_to raise_error

      expect(index_exists?(UNLISTED_INDEX)).to be(true)
      expect(index_exists?('index_cases_on_title_trgm_coalesced')).to be(false)
      expect(index_exists?('index_cases_on_title_trgm', schema: OTHER_SCHEMA)).to be(true)
    end
  end

  describe EnablePgSearchExtensions do
    let(:down_step) { proc { enable_extensions.down } }

    it 'drops owned trigram indexes on cases before disabling pg_trgm' do
      create_leftover_coalesced_temp_index
      expect(trgm_index_names_on_cases).to include('index_cases_on_title_trgm_coalesced')

      expect { suppress_migration_messages { enable_extensions.down } }.not_to raise_error

      expect(trgm_index_names_on_cases & PgSearchMigrationSupport::OWNED_TITLE_TRGM_INDEX_NAMES)
        .to eq([])
    end

    include_examples 'preserves unlisted and foreign-schema trigram indexes'
  end

  describe ReweightCasesTsvForSearch do
    let(:down_step) { proc { reweight_tsv.down } }

    before { suppress_migration_messages { reweight_tsv.up } }

    it 'drops leftover owned coalesced temp indexes when rolling back the tsv reweight' do
      create_leftover_coalesced_temp_index
      expect(trgm_index_names_on_cases).to include('index_cases_on_title_trgm_coalesced')

      expect { suppress_migration_messages { reweight_tsv.down } }.not_to raise_error

      expect(trgm_index_names_on_cases & PgSearchMigrationSupport::OWNED_TITLE_TRGM_INDEX_NAMES)
        .to eq([])
    end

    include_examples 'preserves unlisted and foreign-schema trigram indexes'
  end
end
# rubocop:enable Metrics/BlockLength
