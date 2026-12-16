# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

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

    it 'caches the payload under one versioned key, tagged with the current generation' do
      create(:case, title: 'Cached case')

      first_read = source.payload
      create(:case, title: 'Added later')

      expect(source.payload).to eq(first_read)
      expect(cache.read(described_class::CACHE_KEY))
        .to eq(generation: described_class.generation(cache:), pins: first_read)
    end

    it 'keeps one payload file in a file cache however many edits come in' do
      create(:case, title: 'Cached case')

      Dir.mktmpdir do |dir|
        file_cache = ActiveSupport::Cache::FileStore.new(dir)
        file_source = described_class.new(cache: file_cache)
        3.times do
          file_source.payload
          file_source.expire
        end
        file_source.payload

        expect(Dir.glob(File.join(dir, '**', '*')).count { |path| File.file?(path) }).to eq(2)
      end
    end

    it 'rebuilds a payload stored for an older generation' do
      create(:case, title: 'Current')
      cache.write(described_class::CACHE_KEY,
                  { generation: described_class.generation(cache:) - 1, pins: [{ title: 'Stale' }] })

      expect(source.payload.pluck(:title)).to eq(['Current'])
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

    it 'moves the generation on, so later reads ignore the old payload' do
      old_generation = described_class.generation(cache:)

      source.expire

      expect(described_class.generation(cache:)).to eq(old_generation + 1)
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

  describe '.generation' do
    it 'starts from the clock, not zero, when the cache has none' do
      expect(described_class.generation(cache:)).to be > 10**15
    end

    it 'stays the same until something expires it' do
      expect(described_class.generation(cache:)).to eq(described_class.generation(cache:))
    end
  end
end
