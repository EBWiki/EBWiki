# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rails_helper'
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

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
    connection.select_one(<<~SQL.squish)
      SELECT i.indisvalid,
             pg_get_indexdef(c.oid) AS indexdef
      FROM pg_class c
      JOIN pg_index i ON i.indexrelid = c.oid
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relname = #{connection.quote(name)}
        AND c.relkind = 'i'
    SQL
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

  def invalidate_index(name)
    connection.execute(<<~SQL.squish)
      UPDATE pg_index
      SET indisvalid = false
      WHERE indexrelid = (
        SELECT c.oid
        FROM pg_class c
        JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
          AND c.relname = #{connection.quote(name)}
          AND c.relkind = 'i'
      )
    SQL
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
      invalidate_index(coalesced_temp)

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
      invalidate_index(plain_temp)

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
end
# rubocop:enable Metrics/BlockLength
