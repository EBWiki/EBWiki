# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rails_helper'
require Rails.root.join('lib/pg_search_migration_support')
require Rails.root.join('db/migrate/20261130013000_enable_pg_search_extensions.rb')
require Rails.root.join('db/migrate/20261130020000_reweight_cases_tsv_for_search.rb')
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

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

  def create_leftover_coalesced_temp_index
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY index_cases_on_title_trgm_coalesced
      ON cases USING gin (#{coalesced_expr} gin_trgm_ops)
    SQL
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
    restore_search_migrations
  end

  before do
    suppress_migration_messages { enable_extensions.up }
  end

  describe EnablePgSearchExtensions do
    it 'drops catalog-discovered trigram indexes on cases before disabling pg_trgm' do
      create_leftover_coalesced_temp_index
      expect(trgm_index_names_on_cases).to include('index_cases_on_title_trgm_coalesced')

      expect { suppress_migration_messages { enable_extensions.down } }.not_to raise_error

      expect(trgm_index_names_on_cases).to eq([])
    end
  end

  describe ReweightCasesTsvForSearch do
    it 'drops leftover coalesced temp indexes when rolling back the tsv reweight' do
      suppress_migration_messages { reweight_tsv.up }
      create_leftover_coalesced_temp_index
      expect(trgm_index_names_on_cases).to include('index_cases_on_title_trgm_coalesced')

      expect { suppress_migration_messages { reweight_tsv.down } }.not_to raise_error

      expect(trgm_index_names_on_cases).to eq([])
    end
  end
end
# rubocop:enable Metrics/BlockLength
