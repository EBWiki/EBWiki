# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261130020000_reweight_cases_tsv_for_search.rb')
require Rails.root.join('db/migrate/20261130030000_add_coalesced_title_trgm_index_for_pg_search.rb')

RSpec.describe ReweightCasesTsvForSearch do
  let(:connection) { ActiveRecord::Base.connection }
  let(:migration) { described_class.new }

  def tsv_index_present?
    connection.select_value(<<~SQL.squish).present?
      SELECT 1
      FROM pg_class c
      JOIN pg_namespace n ON n.oid = c.relnamespace
      WHERE n.nspname = 'public'
        AND c.relname = 'index_cases_on_tsv'
        AND c.relkind = 'i'
    SQL
  end

  around do |example|
    example.run
  ensure
    ActiveRecord::Migration.suppress_messages do
      migration.up
      AddCoalescedTitleTrgmIndexForPgSearch.new.up
    end
  end

  it 'does not drop the tsv GIN index before the column rewrite' do
    expect(tsv_index_present?).to be(true)

    migration.send(:drop_owned_title_trgm_indexes_concurrently)

    expect(tsv_index_present?).to be(true)
  end
end
