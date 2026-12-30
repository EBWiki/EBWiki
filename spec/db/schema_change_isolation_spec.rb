# frozen_string_literal: true

require 'rails_helper'
require 'timeout'

RSpec.describe SchemaChangeIsolation do
  describe '.reset!' do
    it 'clears only the current and idle connections under pool.synchronize and resets model columns' do
      current_conn = instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter,
                                     in_use?: true, clear_cache!: nil)
      idle_conn = instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter,
                                  in_use?: false, clear_cache!: nil)
      other_thread_conn = instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter,
                                          in_use?: true, clear_cache!: nil)
      pool = instance_double(ActiveRecord::ConnectionAdapters::ConnectionPool,
                             active_connection?: true,
                             active_connection: current_conn,
                             connections: [current_conn, idle_conn, other_thread_conn])
      allow(pool).to receive(:synchronize).and_yield
      model = class_double(Case, reset_column_information: nil)

      described_class.reset!(pool: pool, models: [model])

      expect(pool).to have_received(:synchronize)
      expect(current_conn).to have_received(:clear_cache!)
      expect(idle_conn).to have_received(:clear_cache!)
      expect(other_thread_conn).not_to have_received(:clear_cache!)
      expect(model).to have_received(:reset_column_information)
    end

    it 'does not touch a connection leased by another thread in the real pool' do
      pool = ActiveRecord::Base.connection_pool
      current_conn = pool.lease_connection
      other_conn = nil
      leased = Queue.new
      release = Queue.new

      worker = Thread.new do
        pool.with_connection do |conn|
          other_conn = conn
          allow(conn).to receive(:clear_cache!).and_call_original
          leased << true
          release.pop
          conn.select_value('SELECT 1')
        end
      end

      Timeout.timeout(10) { leased.pop }
      expect(other_conn).not_to eq(current_conn)
      allow(current_conn).to receive(:clear_cache!).and_call_original

      described_class.reset!(pool: pool, models: [])

      expect(current_conn).to have_received(:clear_cache!)
      expect(other_conn).not_to have_received(:clear_cache!)
    ensure
      release << true
      Timeout.timeout(10) { worker&.value }
    end
  end

  describe 'spec metadata' do
    it 'tags specs under spec/db as schema changing' do |example|
      expect(example.metadata[:schema_changing]).to be(true)
    end
  end

  describe 'a column rewrite between two lookups in a transaction' do
    let(:connection) { ActiveRecord::Base.connection }
    let(:probe_model) do
      Class.new(ApplicationRecord) do
        self.table_name = 'schema_change_isolation_probes'

        def self.name
          'SchemaChangeIsolationProbe'
        end
      end
    end

    around do |example|
      connection.execute(<<~SQL.squish)
        CREATE TABLE schema_change_isolation_probes (id bigserial PRIMARY KEY, label integer)
      SQL
      example.run
    ensure
      connection.execute('DROP TABLE IF EXISTS schema_change_isolation_probes')
    end

    def rewrite_label_column
      connection.execute('ALTER TABLE schema_change_isolation_probes DROP COLUMN label')
      connection.execute('ALTER TABLE schema_change_isolation_probes ADD COLUMN label text')
    end

    def find_in_transaction(id)
      probe_model.transaction do
        expect(connection.open_transactions).to be > 0
        probe_model.find(id)
      end
    end

    def cached_probe_statements_count
      connection.select_value(<<~SQL.squish).to_i
        SELECT count(*)
        FROM pg_prepared_statements
        WHERE statement LIKE '%schema_change_isolation_probes%'
      SQL
    end

    it 'fails without a reset, which is the CI failure this guards against' do
      expect(connection.prepared_statements).to be(true),
        'Expected PostgreSQL prepared_statements to be enabled for the stale-plan negative control'

      probe = probe_model.create!(label: 1)
      find_in_transaction(probe.id)
      expect(cached_probe_statements_count).to be > 0,
        'Expected PostgreSQL to cache a prepared statement for the probe lookup before ALTER TABLE'

      rewrite_label_column

      expect { find_in_transaction(probe.id) }
        .to raise_error(ActiveRecord::PreparedStatementCacheExpired)
    end

    it 'finds the row again after reset!' do
      probe = probe_model.create!(label: 1)
      find_in_transaction(probe.id)
      rewrite_label_column

      described_class.reset!

      expect(find_in_transaction(probe.id).label).to be_nil
    end
  end
end
