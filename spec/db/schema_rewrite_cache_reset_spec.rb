# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SchemaRewriteCacheReset do
  let(:connection) { ActiveRecord::Base.connection }
  let(:model) do
    Class.new(ActiveRecord::Base) do
      self.table_name = 'schema_rewrite_probes'
    end
  end

  around do |example|
    connection.create_table(:schema_rewrite_probes, force: true) do |t|
      t.integer :first_value
      t.integer :moved_value
      t.integer :last_value
    end
    example.run
  ensure
    connection.drop_table(:schema_rewrite_probes, if_exists: true)
  end

  before do
    connection.execute(<<~SQL.squish)
      INSERT INTO schema_rewrite_probes (first_value, moved_value, last_value)
      VALUES (1, 2, 3)
    SQL
  end

  # Same shape as the cases.tsv rewrite: drop a column and add it back with raw
  # ALTER TABLE, so it moves to the end and `SELECT *` returns the columns in a
  # new order. Rails' own add_column clears the statement cache; raw SQL doesn't.
  def move_column_to_end
    connection.execute('ALTER TABLE schema_rewrite_probes DROP COLUMN moved_value')
    connection.execute('ALTER TABLE schema_rewrite_probes ADD COLUMN moved_value integer')
  end

  it 'refuses a statement prepared before the rewrite when it runs inside a transaction' do
    model.find_by(first_value: 1)
    move_column_to_end

    expect { model.transaction { model.find_by(first_value: 1) } }
      .to raise_error(ActiveRecord::PreparedStatementCacheExpired)
  end

  it 'runs the same statement inside a transaction after the reset' do
    model.find_by(first_value: 1)
    move_column_to_end

    described_class.reset!

    expect(model.transaction { model.find_by(first_value: 1) }.last_value).to eq(3)
  end
end
