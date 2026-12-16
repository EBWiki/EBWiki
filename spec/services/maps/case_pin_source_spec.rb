# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::CasePinSource do
  subject(:source) { described_class.new(cache:) }

  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  describe '#payload' do
    it 'returns one pin for each case with coordinates and skips the rest' do
      first = create(:case, title: 'First case')
      second = create(:case, title: 'Second case')
      unmapped = create(:case, title: 'No location')
      unmapped.update_columns(latitude: nil, longitude: nil)

      payload = source.payload

      expect(payload.pluck(:title)).to contain_exactly('First case', 'Second case')
      expect(payload.pluck(:url)).to contain_exactly("/cases/#{first.slug}", "/cases/#{second.slug}")
      expect(payload.first.keys).to eq(%i[lat lng title city url])
    end

    it 'caches the payload under a versioned key' do
      create(:case, title: 'Cached case')

      first_read = source.payload
      create(:case, title: 'Added later')

      expect(source.payload).to eq(first_read)
      expect(cache.read(described_class::CACHE_KEY)).to eq(first_read)
    end

    it 'uses the scope it is given' do
      create(:case, title: 'Included')
      create(:case, title: 'Excluded')

      scoped = described_class.new(scope: Case.with_location.where(title: 'Included'), cache:)

      expect(scoped.payload.pluck(:title)).to eq(['Included'])
    end
  end

  describe '#expire' do
    it 'makes the next read go back to the database' do
      create(:case, title: 'Before')
      source.payload
      create(:case, title: 'After')

      source.expire

      expect(source.payload.pluck(:title)).to contain_exactly('Before', 'After')
    end
  end
end
