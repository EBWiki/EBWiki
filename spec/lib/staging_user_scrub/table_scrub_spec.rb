# frozen_string_literal: true

require 'rails_helper'
require 'staging_user_scrub'

RSpec.describe StagingUserScrub::TableScrub do
  let(:versions) do
    Class.new(ApplicationRecord) { self.table_name = 'versions' }
  end

  it 'overwrites the listed columns on every row and reports nothing left' do
    versions.create!(item_type: 'Case', item_id: 1, event: 'update', ip: '198.51.100.4')
    versions.create!(item_type: 'Case', item_id: 2, event: 'update', ip: nil)
    scrub = described_class.new(table: 'versions', label: 'edit-history IPs', values: { ip: nil })

    expect(scrub.leftover).to eq(1)
    scrub.call

    expect(versions.where.not(ip: nil).count).to eq(0)
    expect(scrub.leftover).to eq(0)
  end

  it 'treats a value other than the replacement as left over' do
    versions.create!(item_type: 'Case', item_id: 1, event: 'update', comment: 'kept')
    scrub = described_class.new(table: 'versions', label: 'comments', values: { comment: '' })

    expect(scrub.leftover).to eq(1)
  end

  it 'skips a table this database does not have' do
    scrub = described_class.new(table: 'no_such_table', label: 'missing', values: { ip: nil })

    expect { scrub.call }.not_to raise_error
    expect(scrub.leftover).to eq(0)
  end
end
