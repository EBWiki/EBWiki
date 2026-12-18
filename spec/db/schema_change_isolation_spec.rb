# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SchemaChangeIsolation do
  describe '.reset!' do
    it 'clears the cache of every pooled connection and every model column cache' do
      connections = Array.new(2) do
        instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter, clear_cache!: nil)
      end
      pool = instance_double(ActiveRecord::ConnectionAdapters::ConnectionPool,
                             connections: connections)
      model = class_double(Case, reset_column_information: nil)

      described_class.reset!(pool: pool, models: [model])

      expect(connections).to all(have_received(:clear_cache!))
      expect(model).to have_received(:reset_column_information)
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
      probe_model.transaction { probe_model.find(id) }
    end

    it 'fails without a reset, which is the CI failure this guards against' do
      probe = probe_model.create!(label: 1)
      find_in_transaction(probe.id)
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
