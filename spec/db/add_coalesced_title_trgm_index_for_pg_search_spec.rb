# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rails_helper'
require Rails.root.join('lib/pg_search_migration_support')
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

MIGRATION_SWAP_OTHER_SCHEMA = 'migration_swap_other'

RSpec.describe AddCoalescedTitleTrgmIndexForPgSearch, :postgresql do
  let(:connection) { ActiveRecord::Base.connection }
  let(:migration) { described_class.new }
  let(:coalesced_expr) { described_class::COALESCED_TITLE_EXPR }
  let(:live_index) { described_class::LIVE_INDEX }
  let(:coalesced_temp) { described_class::COALESCED_INDEX }
  let(:plain_temp) { described_class::PLAIN_INDEX }

  around do |example|
    example.run
  ensure
    drop_foreign_same_named_index
    suppress_migration_messages { migration.up }
  end

  def suppress_migration_messages(&)
    ActiveRecord::Migration.suppress_messages(&)
  end

  def run_up
    suppress_migration_messages { migration.up }
  end

  def run_down
    suppress_migration_messages { migration.down }
  end

  def index_catalog(name)
    entry = PgSearchMigrationSupport.index_entry_on_cases_table(connection, name)
    return unless entry

    { 'indisvalid' => entry.valid?, 'indexdef' => entry.definition }
  end

  def drop_index_concurrently(name)
    connection.execute("DROP INDEX CONCURRENTLY IF EXISTS #{connection.quote_table_name(name)}")
  end

  def create_plain_live_index
    drop_index_concurrently(live_index)
    drop_index_concurrently(coalesced_temp)
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY #{live_index}
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def create_coalesced_temp_index
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY #{coalesced_temp}
      ON cases USING gin (#{coalesced_expr} gin_trgm_ops)
    SQL
  end

  def create_plain_temp_index
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY #{plain_temp}
      ON cases USING gin (title gin_trgm_ops)
    SQL
  end

  def create_coalesced_live_index
    drop_index_concurrently(live_index)
    drop_index_concurrently(coalesced_temp)
    connection.execute(<<~SQL.squish)
      CREATE INDEX CONCURRENTLY #{live_index}
      ON cases USING gin (#{coalesced_expr} gin_trgm_ops)
    SQL
  end

  # rubocop:disable Metrics/MethodLength
  def simulate_invalid_index(name)
    entry = PgSearchMigrationSupport.index_entry_on_cases_table(connection, name)
    invalid = IndexCatalogEntry.new(valid: false, definition: entry.definition)
    seen_invalid = false
    allow(migration).to receive(:index_entry) do |index_name|
      if index_name == name && !seen_invalid
        seen_invalid = true
        invalid
      else
        PgSearchMigrationSupport.index_entry_on_cases_table(connection, index_name)
      end
    end
  end
  # rubocop:enable Metrics/MethodLength

  def create_foreign_same_named_index
    connection.execute("CREATE SCHEMA IF NOT EXISTS #{MIGRATION_SWAP_OTHER_SCHEMA}")
    connection.execute(<<~SQL.squish)
      CREATE TABLE IF NOT EXISTS #{MIGRATION_SWAP_OTHER_SCHEMA}.cases_stub (title text)
    SQL
    connection.execute(<<~SQL.squish)
      CREATE INDEX IF NOT EXISTS #{live_index}
      ON #{MIGRATION_SWAP_OTHER_SCHEMA}.cases_stub USING gin (title gin_trgm_ops)
    SQL
  end

  def drop_foreign_same_named_index
    connection.execute(
      "DROP INDEX CONCURRENTLY IF EXISTS #{MIGRATION_SWAP_OTHER_SCHEMA}.#{live_index}"
    )
    connection.execute("DROP TABLE IF EXISTS #{MIGRATION_SWAP_OTHER_SCHEMA}.cases_stub")
    connection.execute("DROP SCHEMA IF EXISTS #{MIGRATION_SWAP_OTHER_SCHEMA}")
  end

  # rubocop:disable Metrics/AbcSize
  def assert_single_valid_live_coalesced
    live = index_catalog(live_index)
    expect(live).to be_present
    expect(live['indisvalid']).to be_in([true, 't'])
    expect(live['indexdef']).to match(/coalesce.*title/i)
    expect(index_catalog(coalesced_temp)).to be_nil
  end
  # rubocop:enable Metrics/AbcSize

  # rubocop:disable Metrics/AbcSize
  def assert_single_valid_live_plain
    live = index_catalog(live_index)
    expect(live).to be_present
    expect(live['indisvalid']).to be_in([true, 't'])
    expect(live['indexdef']).to match(/\(\s*title\s+gin_trgm_ops\s*\)/i)
    expect(live['indexdef']).not_to match(/coalesce/i)
    expect(index_catalog(plain_temp)).to be_nil
  end
  # rubocop:enable Metrics/AbcSize

  describe '#up' do
    it 'rebuilds an invalid coalesced temp index and reaches the coalesced live index' do
      create_plain_live_index
      create_coalesced_temp_index
      simulate_invalid_index(coalesced_temp)

      run_up

      assert_single_valid_live_coalesced
    end

    it 'drops a plain live index and renames a valid coalesced temp index' do
      create_plain_live_index
      create_coalesced_temp_index

      run_up

      assert_single_valid_live_coalesced
    end

    it 'renames when the plain live index is already gone' do
      drop_index_concurrently(live_index)
      create_coalesced_temp_index

      run_up

      assert_single_valid_live_coalesced
    end

    it 'does not disturb a same-named index on another schema during the swap' do
      create_foreign_same_named_index
      create_plain_live_index
      create_coalesced_temp_index

      run_up

      assert_single_valid_live_coalesced
      expect(
        connection.select_value(<<~SQL.squish).present?
          SELECT 1
          FROM pg_class c
          JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = #{connection.quote(MIGRATION_SWAP_OTHER_SCHEMA)}
            AND c.relname = #{connection.quote(live_index)}
            AND c.relkind = 'i'
        SQL
      ).to be(true)
    end

    it 'no-ops when the live index is already a valid coalesced index' do
      create_coalesced_live_index

      expect { run_up }.not_to(change { index_catalog(live_index)&.dig('indexdef') })

      assert_single_valid_live_coalesced
    end
  end

  describe '#down' do
    before do
      create_coalesced_live_index
    end

    it 'rebuilds an invalid plain temp index and restores the plain live index' do
      create_coalesced_temp_index # stray name collision avoided: start from coalesced live
      drop_index_concurrently(coalesced_temp)
      create_plain_temp_index
      simulate_invalid_index(plain_temp)

      run_down

      assert_single_valid_live_plain
    end

    it 'drops the coalesced live index and renames a valid plain temp index' do
      create_plain_temp_index

      run_down

      assert_single_valid_live_plain
    end

    it 'renames when the coalesced live index is already gone' do
      create_plain_temp_index
      drop_index_concurrently(live_index)

      run_down

      assert_single_valid_live_plain
    end

    it 'no-ops when the live index is already a valid plain index' do
      drop_index_concurrently(live_index)
      connection.execute(<<~SQL.squish)
        CREATE INDEX CONCURRENTLY #{live_index}
        ON cases USING gin (title gin_trgm_ops)
      SQL

      expect { run_down }.not_to(change { index_catalog(live_index)&.dig('indexdef') })

      assert_single_valid_live_plain
    end
  end

  describe 'SHAPES' do
    it 'describes exactly the two directions, each with its own temporary index' do
      expect(described_class::SHAPES.keys).to contain_exactly(:coalesced, :plain)
      expect(described_class::SHAPES.values.map { |s| s[:temp_index] })
        .to contain_exactly(coalesced_temp, plain_temp)
    end

    it 'names a predicate PgSearchMigrationSupport provides for each shape' do
      described_class::SHAPES.each_value do |shape|
        expect(PgSearchMigrationSupport).to respond_to(shape.fetch(:matcher))
      end
    end
  end
end
# rubocop:enable Metrics/BlockLength
