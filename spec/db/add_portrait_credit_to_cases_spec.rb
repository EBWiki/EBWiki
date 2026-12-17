# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261212150000_add_portrait_credit_to_cases.rb')

RSpec.describe AddPortraitCreditToCases do
  let(:connection) { ActiveRecord::Base.connection }
  let(:credit_columns) { %w[portrait_creator portrait_source_url portrait_license portrait_license_url] }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(direction) }
    Case.reset_column_information
  end

  def credit_columns_present
    connection.columns(:cases).select { |column| credit_columns.include?(column.name) }
  end

  after do
    # The suite doesn't wrap examples in a transaction, so put the columns
    # back if an expectation failed between down and up.
    migrate(:up) if credit_columns_present.empty?
  end

  it 'drops the four credit columns on the way down and adds them back as strings on the way up' do
    migrate(:down)
    expect(credit_columns_present).to be_empty

    migrate(:up)
    expect(credit_columns_present.map(&:name)).to match_array(credit_columns)
    expect(credit_columns_present.map(&:type).uniq).to eq([:string])
  end
end
