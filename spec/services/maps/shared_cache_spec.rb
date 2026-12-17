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
end
