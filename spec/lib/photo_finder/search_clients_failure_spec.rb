# frozen_string_literal: true

require 'rails_helper'
require 'photo_finder/openverse_client'
require 'photo_finder/wikimedia_commons_client'

RSpec.describe 'Photo finder search clients when the source fails' do
  clients = {
    PhotoFinder::OpenverseClient => [
      'openverse', %r{\Ahttps://api\.openverse\.org/v1/images/}
    ],
    PhotoFinder::WikimediaCommonsClient => [
      'wikimedia_commons', %r{\Ahttps://commons\.wikimedia\.org/w/api\.php}
    ]
  }

  clients.each do |client_class, (source, endpoint)|
    describe client_class do
      subject(:client) { client_class.new }

      before do
        allow(Rails.logger).to receive(:warn)
        allow(Rollbar).to receive(:warning)
      end

      it 'logs and reports a timeout, and returns no results' do
        stub_request(:get, endpoint).to_timeout

        expect(client.search('Jordan Rivera Albany')).to eq([])
        expect(Rails.logger).to have_received(:warn)
          .with(/\[PhotoFinder\] #{source} search failed: /)
        expect(Rollbar).to have_received(:warning)
          .with(kind_of(Timeout::Error), photo_finder_source: source)
      end

      it 'logs and reports an HTTP error status, and returns no results' do
        stub_request(:get, endpoint).to_return(status: 503, body: 'Service Unavailable')

        expect(client.search('Jordan Rivera Albany')).to eq([])
        expect(Rails.logger).to have_received(:warn)
          .with("[PhotoFinder] #{source} search returned HTTP 503")
        expect(Rollbar).to have_received(:warning)
          .with(/returned HTTP 503/, photo_finder_source: source, http_status: 503)
      end

      it 'logs and reports a body that is not valid JSON, and returns no results' do
        stub_request(:get, endpoint).to_return(
          status: 200, body: '{not json', headers: { 'Content-Type' => 'application/json' }
        )

        expect(client.search('Jordan Rivera Albany')).to eq([])
        expect(Rollbar).to have_received(:warning)
          .with(kind_of(JSON::ParserError), photo_finder_source: source)
      end

      it 'lets an unexpected error raise instead of hiding it' do
        allow(HTTParty).to receive(:get).and_raise(NoMethodError, 'bug in the client')

        expect { client.search('Jordan Rivera Albany') }.to raise_error(NoMethodError)
        expect(Rollbar).not_to have_received(:warning)
      end

      it 'reports nothing when the search succeeds with no matches' do
        stub_request(:get, endpoint).to_return(
          status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' }
        )

        expect(client.search('Jordan Rivera Albany')).to eq([])
        expect(Rollbar).not_to have_received(:warning)
      end
    end
  end
end
