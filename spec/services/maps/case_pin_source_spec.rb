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
      expect(cache.read(described_class.cache_key(cache:))).to eq(first_read)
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

    it 'moves the cache key on, so later reads ignore the old payload' do
      old_key = described_class.cache_key(cache:)

      source.expire

      expect(described_class.cache_key(cache:)).not_to eq(old_key)
    end

    it 'stops a read that started before an edit from writing the old pins back' do
      this_case = create(:case, title: 'Before')
      allow(source).to receive(:pins).and_wrap_original do |original|
        original.call.tap do
          this_case.update_columns(title: 'After')
          described_class.expire(cache:)
        end
      end

      expect(source.payload.pluck(:title)).to eq(['Before'])
      expect(described_class.new(cache:).payload.pluck(:title)).to eq(['After'])
    end
  end

  describe '.cache_key' do
    it 'starts the generation from the clock, not zero, when the cache has none' do
      expect(described_class.cache_key(cache:)).to match(%r{\Amaps/case_pins/v1/g\d{16,}\z})
    end

    it 'keeps the same key until something expires it' do
      expect(described_class.cache_key(cache:)).to eq(described_class.cache_key(cache:))
    end
  end
end
