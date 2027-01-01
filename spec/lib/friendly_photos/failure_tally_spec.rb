# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::FailureTally do
  subject(:tally) { described_class.new(inner) }

  let(:inner) do
    Class.new do
      attr_reader :events

      def initialize
        @events = []
      end

      def report(event:, **)
        @events << event
      end
    end.new
  end

  def fail_search(provider, error)
    tally.report(event: 'friendly_photos_source_search_failed', error: error, provider: provider)
  end

  it 'counts failed searches by provider and reason, most common first' do
    2.times { fail_search('wikipedia', FriendlyPhotos::RequestError.new('http_429')) }
    fail_search('openverse', FriendlyPhotos::RequestError.new('network_error'))

    expect(tally.to_h).to eq('wikipedia http_429' => 2, 'openverse network_error' => 1)
  end

  it 'names other errors by class, not message, so nothing private leaks' do
    fail_search('commons', ArgumentError.new('secret detail'))

    expect(tally.to_h).to eq('commons ArgumentError' => 1)
  end

  it 'passes every event on and ignores events that are not search failures' do
    tally.report(event: 'friendly_photos_rights_lookup_failed', provider: 'commons')
    fail_search('commons', nil)

    expect(inner.events).to eq(%w[friendly_photos_rights_lookup_failed friendly_photos_source_search_failed])
    expect(tally.to_h).to eq('commons unknown' => 1)
  end

  it 'counts correctly from many threads at once' do
    Array.new(8) do
      Thread.new { 50.times { fail_search('commons', FriendlyPhotos::RequestError.new('http_503')) } }
    end.each(&:join)

    expect(tally.to_h).to eq('commons http_503' => 400)
  end
end
