# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Maps::SharedCache do
  include TwoRedisRequests

  describe '.read' do
    it 'reads what another request wrote after this request already read the key' do
      with_two_redis_requests do |this_request, other_request|
        this_request.write('key', 'old')

        this_request.with_local_cache do
          this_request.read('key')
          other_request.write('key', 'new')

          expect(this_request.read('key')).to eq('old')
          expect(described_class.read(this_request, 'key')).to eq('new')
        end
      end
    end

    it "leaves the request's own copy as it was" do
      with_two_redis_requests do |this_request, other_request|
        this_request.write('key', 'old')

        this_request.with_local_cache do
          this_request.read('key')
          other_request.write('key', 'new')
          described_class.read(this_request, 'key')

          expect(this_request.read('key')).to eq('old')
        end
      end
    end

    it 'passes read options on, such as raw counters' do
      with_two_redis_requests do |this_request, _other_request|
        this_request.increment('counter')

        expect(described_class.read(this_request, 'counter', raw: true).to_i).to eq(1)
      end
    end

    it 'reads a store without a request-local cache directly' do
      store = Class.new { def read(key, **options) = [key, options] }.new

      expect(described_class.read(store, 'key', raw: true)).to eq(['key', { raw: true }])
    end
  end

  describe '.write' do
    let(:error_reporter) { instance_spy(ActiveSupport::ErrorReporter) }

    it 'writes the value with the options given' do
      cache = ActiveSupport::Cache::MemoryStore.new

      described_class.write(cache, 'key', 'value', error_reporter:, expires_in: 1.minute)

      expect(cache.read('key')).to eq('value')
      expect(error_reporter).not_to have_received(:report)
    end

    it 'reports a write the store refuses instead of raising it' do
      unwritable_store = Class.new(ActiveSupport::Cache::MemoryStore) do
        def write_entry(*) = raise(Errno::EROFS)
      end
      cache = stub_const('ReadOnlyMemoryStore', unwritable_store).new

      expect(described_class.write(cache, 'key', 'value', error_reporter:)).to be_nil
      expect(error_reporter).to have_received(:report)
        .with(an_instance_of(Errno::EROFS), handled: true, severity: :warning, context: { cache_key: 'key' })
    end
  end
end
