# frozen_string_literal: true

require 'rails_helper'
require 'data_counts'

RSpec.describe DataCounts::Snapshot do
  subject(:snapshot) { described_class.new(connection: ActiveRecord::Base.connection) }

  let!(:first_case) { create(:case) }
  let!(:second_case) { create(:case) }
  let!(:follower) { create(:user) }
  let!(:unconfirmed) { create(:user).tap { |u| u.update_column(:confirmed_at, nil) } }

  before { follower.follow(first_case) }

  describe '#counts' do
    it 'counts each table the way ActiveRecord does' do
      expect(snapshot.counts).to eq(
        'cases' => Case.count,
        'users' => User.count,
        'confirmed_users' => User.where.not(confirmed_at: nil).count,
        'follows' => Follow.count,
        'case_follows' => Follow.where(followable_type: 'Case').count,
        'versions' => PaperTrail::Version.count,
        'case_versions' => PaperTrail::Version.where(item_type: 'Case').count
      )
    end

    it 'counts the rows created in this example' do
      counts = snapshot.counts
      expect(counts['cases']).to eq(2)
      expect(counts['users']).to eq(2)
      expect(counts['confirmed_users']).to eq(1)
      expect(counts['case_follows']).to eq(1)
    end

    it 'returns integers' do
      expect(snapshot.counts.values).to all(be_an(Integer))
    end

    it 'runs only SELECT statements' do
      statements = []
      callback = ->(*, payload) { statements << payload[:sql] unless payload[:name] == 'SCHEMA' }
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { snapshot.counts }

      expect(statements.size).to eq(DataCounts::METRICS.size)
      expect(statements).to all(match(/\A\s*SELECT\b/i))
    end

    it 'leaves every count unchanged' do
      before_counts = snapshot.counts
      snapshot.counts
      expect(snapshot.counts).to eq(before_counts)
    end
  end

  describe '#to_h' do
    let(:clock) { class_double(Time, now: Time.utc(2026, 11, 30, 12, 0, 0)) }

    it 'adds the time and the database name' do
      result = described_class.new(connection: ActiveRecord::Base.connection, clock: clock).to_h
      expect(result['generated_at']).to eq('2026-11-30T12:00:00Z')
      expect(result['database']).to eq(ActiveRecord::Base.connection.current_database)
      expect(result['counts']['cases']).to eq(2)
    end
  end

  describe '#to_json' do
    it 'round-trips through JSON' do
      expect(JSON.parse(snapshot.to_json)['counts']).to eq(snapshot.counts)
    end
  end
end
