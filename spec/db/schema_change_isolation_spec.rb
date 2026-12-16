# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SchemaChangeIsolation do
  describe '.reset!' do
    it 'clears the connection cache and every model column cache' do
      connection = instance_double(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter)
      model = class_double(Case)
      allow(connection).to receive(:clear_cache!)
      allow(model).to receive(:reset_column_information)

      described_class.reset!(connection: connection, models: [model])

      expect(connection).to have_received(:clear_cache!)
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
      Class.new(ApplicationRecord) { self.table_name = 'schema_change_isolation_probes' }
    end

    around do |example|
      connection.execute(<<~SQL.squish)
        CREATE TABLE schema_change_isolation_probes (id bigserial PRIMARY KEY, label integer)
      SQL
      stub_const('SchemaChangeIsolationProbe', probe_model)
      example.run
    ensure
      connection.execute('DROP TABLE IF EXISTS schema_change_isolation_probes')
    end

    def rewrite_label_column
      connection.execute('ALTER TABLE schema_change_isolation_probes DROP COLUMN label')
      connection.execute('ALTER TABLE schema_change_isolation_probes ADD COLUMN label text')
    end

    def find_in_transaction(id)
      SchemaChangeIsolationProbe.transaction { SchemaChangeIsolationProbe.find(id) }
    end

    it 'fails without a reset, which is the CI failure this guards against' do
      probe = SchemaChangeIsolationProbe.create!(label: 1)
      find_in_transaction(probe.id)
      rewrite_label_column

      expect { find_in_transaction(probe.id) }
        .to raise_error(ActiveRecord::PreparedStatementCacheExpired)
    end

    it 'finds the row again after reset!' do
      probe = SchemaChangeIsolationProbe.create!(label: 1)
      find_in_transaction(probe.id)
      rewrite_label_column

      described_class.reset!

      expect(find_in_transaction(probe.id).label).to be_nil
    end
  end
end
