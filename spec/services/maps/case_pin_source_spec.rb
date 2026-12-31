# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe Maps::CasePinSource do
  include TwoRedisRequests

  subject(:source) { described_class.new(cache:, clock:) }

  let(:cache) { ActiveSupport::Cache::MemoryStore.new }
  let(:clock) { Struct.new(:current).new(Time.zone.parse('2026-12-16 12:00')) }

  # Moves the clock past the window in which a checked payload is trusted without a fingerprint.
  def after_recheck_interval
    clock.current += described_class::FINGERPRINT_RECHECK_INTERVAL + 1.second
  end

  describe '#payload when the cache refuses writes' do
    subject(:source) { described_class.new(cache:, clock:, error_reporter:) }

    # A file cache on a full or read-only disk raises on every write. The store is named, since
    # Rails names its request-local cache after the store's class.
    let(:cache) do
      unwritable_store = Class.new(ActiveSupport::Cache::MemoryStore) do
        def write_entry(*) = raise(Errno::ENOSPC)
      end
      stub_const('UnwritableMemoryStore', unwritable_store).new
    end
    let(:error_reporter) { instance_spy(ActiveSupport::ErrorReporter) }

    it 'returns the pins from the database and reports each failed write' do
      create(:case, title: 'Only case')

      expect(source.payload.pluck(:title)).to eq(['Only case'])
      expect(error_reporter).to have_received(:report)
        .with(an_instance_of(Errno::ENOSPC), handled: true, severity: :warning,
                                             context: { cache_key: described_class::GENERATION_KEY })
      expect(error_reporter).to have_received(:report)
        .with(an_instance_of(Errno::ENOSPC), handled: true, severity: :warning,
                                             context: { cache_key: source.cache_key })
    end

    it 'shows a change on the next read after the recheck interval' do
      edited = create(:case, title: 'Before')
      source.payload
      edited.update_columns(title: 'After')
      after_recheck_interval

      expect(source.payload.pluck(:title)).to eq(['After'])
    end
  end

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

    it 'caches the payload under one versioned key for its scope, tagged with its generation and fingerprint' do
      cached_case = create(:case, title: 'Cached case')

      first_read = source.payload
      cached_case.update_columns(updated_at: 1.day.from_now)

      expect(source.payload).to eq(first_read)
      expect(cache.read(source.cache_key))
        .to eq(generation: described_class.generation(cache:), fingerprint: source.fingerprint,
               pins: first_read, built_at: clock.current, checked_at: clock.current)
    end

    it 'drops a removed case even when nothing expired the cache' do
      create(:case, title: 'Kept')
      removed = create(:case, title: 'Removed')
      source.payload

      removed.delete
      after_recheck_interval

      expect(source.payload.pluck(:title)).to eq(['Kept'])
    end

    it 'shows an edit even when nothing expired the cache' do
      edited = create(:case, title: 'Before')
      source.payload

      edited.update_columns(title: 'After', updated_at: 1.minute.from_now)
      after_recheck_interval

      expect(source.payload.pluck(:title)).to eq(['After'])
    end

    it 'shows an edit that left the update time behind another case' do
      edited = create(:case, title: 'Before')
      create(:case, title: 'Updated last').update_columns(updated_at: 1.day.from_now)
      source.payload

      edited.update_columns(title: 'After', updated_at: 1.minute.from_now)
      after_recheck_interval

      expect(source.payload.pluck(:title)).to contain_exactly('After', 'Updated last')
    end

    it 'shows an edit that kept the old update time' do
      edited = create(:case, city: 'Albany')
      source.payload

      edited.update_columns(city: 'Troy')
      after_recheck_interval

      expect(source.payload.pluck(:city)).to eq(['Troy'])
    end

    it 'shows text moved between columns, even across characters that could be separators' do
      edited = create(:case, title: 'Alice|Bob', city: 'Albany')
      source.payload

      edited.update_columns(title: 'Alice', city: 'Bob|Albany')
      after_recheck_interval

      expect(source.payload.first.values_at(:title, :city)).to eq(['Alice', 'Bob|Albany'])
    end

    it 'stores the fingerprint of the rows it built, not of an earlier moment' do
      kept = create(:case, title: 'Before')
      source.payload
      kept.update_columns(title: 'Kept')
      after_recheck_interval
      inserted = false
      allow(source).to receive(:fingerprint).and_wrap_original do |original|
        original.call.tap do
          unless inserted
            inserted = true
            create(:case, title: 'Added mid-rebuild')
          end
        end
      end
      source.payload

      Case.find_by!(title: 'Added mid-rebuild').delete
      after_recheck_interval

      expect(described_class.new(cache:, clock:).payload.pluck(:title)).to eq(['Kept'])
    end

    it 'shows a case added in place of a removed one even when nothing expired the cache' do
      create(:case, title: 'Kept')
      removed = create(:case, title: 'Removed')
      source.payload
      latest = Case.maximum(:updated_at)

      removed.delete
      create(:case, title: 'Added').update_columns(updated_at: latest)
      after_recheck_interval

      expect(source.payload.pluck(:title)).to contain_exactly('Kept', 'Added')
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

    it 'trusts pins checked within the recheck interval without reading every case again' do
      create(:case, title: 'Cached case')
      source.payload
      clock.current += described_class::FINGERPRINT_RECHECK_INTERVAL - 1.second
      allow(source).to receive(:fingerprint).and_call_original

      source.payload

      expect(source).not_to have_received(:fingerprint)
    end

    it 'checks the fingerprint again once the interval has passed, and trusts the pins anew' do
      create(:case, title: 'Cached case')
      first_read = source.payload
      after_recheck_interval
      allow(source).to receive(:fingerprint).and_call_original

      2.times { expect(source.payload).to eq(first_read) }

      expect(source).to have_received(:fingerprint).once
      expect(cache.read(source.cache_key)[:checked_at]).to eq(clock.current)
    end

    it 'keeps the payload\'s lifetime from its build when a check renews it' do
      create(:case, title: 'Cached case')
      source.payload
      clock.current += 2.hours
      allow(cache).to receive(:write).and_call_original

      source.payload

      expect(cache).to have_received(:write)
        .with(source.cache_key, hash_including(checked_at: clock.current),
              expires_in: described_class::CACHE_TTL - 2.hours)
    end

    it 'rebuilds pins older than the cache lifetime even when the fingerprint still matches' do
      create(:case, title: 'Current')
      cache.write(source.cache_key,
                  { generation: described_class.generation(cache:), fingerprint: source.fingerprint,
                    pins: [{ title: 'Old' }], built_at: clock.current - described_class::CACHE_TTL,
                    checked_at: clock.current - 1.hour })

      expect(source.payload.pluck(:title)).to eq(['Current'])
      expect(cache.read(source.cache_key)[:built_at]).to eq(clock.current)
    end

    it 'rebuilds a stored payload that has no build time' do
      create(:case, title: 'Current')
      cache.write(source.cache_key,
                  { generation: described_class.generation(cache:), fingerprint: source.fingerprint,
                    pins: [{ title: 'Old' }] })

      expect(source.payload.pluck(:title)).to eq(['Current'])
    end

    it 'still shows a change that expired the cache within the interval' do
      edited = create(:case, title: 'Before')
      source.payload

      edited.update_columns(title: 'After')
      described_class.expire(cache:)

      expect(source.payload.pluck(:title)).to eq(['After'])
    end

    it 'checks again when the stored check time is ahead of the clock' do
      edited = create(:case, title: 'Before')
      source.payload
      clock.current -= 1.hour

      edited.update_columns(title: 'After')

      expect(source.payload.pluck(:title)).to eq(['After'])
    end

    it 'returns checked pins unwritten when their lifetime runs out during the check' do
      create(:case, title: 'Kept')
      source.payload
      built = cache.read(source.cache_key)
      clock.current += described_class::CACHE_TTL - 1.second
      allow(source).to receive(:fingerprint).and_wrap_original do |original|
        original.call.tap { clock.current += 2.seconds }
      end

      expect(source.payload.pluck(:title)).to eq(['Kept'])
      expect(cache.read(source.cache_key)).to eq(built)
    end

    it 'stamps a check with the time its read began, not when it finished' do
      create(:case, title: 'Kept')
      source.payload
      after_recheck_interval
      started = clock.current
      allow(source).to receive(:fingerprint).and_wrap_original do |original|
        original.call.tap { clock.current += 10.seconds }
      end
      source.payload

      expect(cache.read(source.cache_key)[:checked_at]).to eq(started)
    end

    it 'does not let a slow check put back a case that a later read already removed' do
      create(:case, title: 'Kept')
      removed = create(:case, title: 'Removed')
      source.payload
      after_recheck_interval
      allow(source).to receive(:fingerprint).and_wrap_original do |original|
        original.call.tap do
          removed.delete
          clock.current += 1.second
          described_class.new(cache:, clock:).payload
        end
      end
      source.payload

      expect(described_class.new(cache:, clock:).payload.pluck(:title)).to eq(['Kept'])
    end

    it 'does not let a slow check put back a removed case through the request-local cache' do
      create(:case, title: 'Kept')
      removed = create(:case, title: 'Removed')

      with_two_redis_requests do |slow_request, other_request|
        slow = described_class.new(cache: slow_request, clock:)
        slow.payload
        after_recheck_interval
        allow(slow).to receive(:fingerprint).and_wrap_original do |original|
          original.call.tap do
            removed.delete
            clock.current += 1.second
            described_class.new(cache: other_request, clock:).payload
          end
        end
        slow_request.with_local_cache { slow.payload }

        expect(described_class.new(cache: other_request, clock:).payload.pluck(:title)).to eq(['Kept'])
      end
    end

    it 'rebuilds a payload stored for an older generation' do
      create(:case, title: 'Current')
      cache.write(source.cache_key,
                  { generation: described_class.generation(cache:) - 1,
                    fingerprint: source.fingerprint, pins: [{ title: 'Stale' }],
                    built_at: clock.current, checked_at: clock.current })

      expect(source.payload.pluck(:title)).to eq(['Current'])
    end

    it 'uses the scope it is given' do
      create(:case, title: 'Included')
      create(:case, title: 'Excluded')

      scoped = described_class.new(scope: Case.with_location.where(title: 'Included'), cache:)

      expect(scoped.payload.pluck(:title)).to eq(['Included'])
    end

    it 'keeps a narrower scope and the full map apart in the cache' do
      create(:case, title: 'Included')
      create(:case, title: 'Excluded')
      scoped = described_class.new(scope: Case.with_location.where(title: 'Included'), cache:, clock:)

      expect(source.payload.pluck(:title)).to contain_exactly('Included', 'Excluded')
      expect(scoped.payload.pluck(:title)).to eq(['Included'])
      expect(source.payload.pluck(:title)).to contain_exactly('Included', 'Excluded')
      expect(scoped.cache_key).not_to eq(source.cache_key)
    end

    it 'honours an ordered, limited scope for both the pins and the fingerprint' do
      create(:case, title: 'Older').update_columns(updated_at: 2.days.ago)
      newest = create(:case, title: 'Newest')
      newest.update_columns(updated_at: 1.minute.ago)
      recent = described_class.new(scope: Case.with_location.order(updated_at: :desc).limit(1),
                                   cache:, clock:)
      before = recent.fingerprint

      expect(recent.payload.pluck(:title)).to eq(['Newest'])
      Case.find_by(title: 'Older').update_columns(city: 'Elsewhere')
      expect(recent.fingerprint).to eq(before)
    end

    it 'gives the same scope the same key in every source' do
      expect(described_class.new(cache:).cache_key).to eq(source.cache_key)
      expect(source.cache_key).to start_with("#{described_class::CACHE_KEY}/")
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
      allow(source).to receive(:pin_rows).and_wrap_original do |original|
        original.call.tap do
          this_case.update_columns(title: 'After')
          described_class.expire(cache:)
        end
      end

      expect(source.payload.pluck(:title)).to eq(['Before'])
      expect(described_class.new(cache:).payload.pluck(:title)).to eq(['After'])
    end
  end

  describe '#fingerprint' do
    it 'is a digest that stays the same while the pins do' do
      this_case = create(:case)
      before = source.fingerprint

      this_case.update_columns(updated_at: 1.day.from_now)

      expect(before).to match(/\A\h{32}\z/)
      expect(source.fingerprint).to eq(before)
    end

    it 'changes when any pin column changes' do
      this_case = create(:case)

      changes = { title: 'New title', slug: 'new-slug', city: 'Troy', latitude: 1.5, longitude: 2.5 }
      changes.each do |column, value|
        before = source.fingerprint
        this_case.update_columns(column => value)

        expect(source.fingerprint).not_to eq(before), "#{column} did not change the fingerprint"
      end
    end

    it 'covers only the scope it is given' do
      create(:case, title: 'Included')
      scoped = described_class.new(scope: Case.with_location.where(title: 'Included'), cache:)
      before = scoped.fingerprint

      create(:case, title: 'Excluded')

      expect(scoped.fingerprint).to eq(before)
    end

    it 'matches the digest a rebuild stores, so a fresh cache is served without rebuilding' do
      create(:case, title: 'Ünïcode | "quoted"').update_columns(city: 'Back\\slash, tab\there')
      create(:case, title: 'Second', city: 'Albany')

      source.payload

      expect(cache.read(source.cache_key)[:fingerprint]).to eq(source.fingerprint)
    end

    it 'is nil when the scope is empty' do
      expect(source.fingerprint).to be_nil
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
