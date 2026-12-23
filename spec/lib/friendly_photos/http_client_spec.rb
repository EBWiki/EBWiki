# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::HttpClient do
  subject(:client) { described_class.new(user_agent: 'EBWiki photo finder') }

  let(:url) { 'https://commons.wikimedia.org/w/api.php' }

  it 'sends the user agent and returns parsed JSON' do
    stub = stub_request(:get, url)
           .with(query: { action: 'query' }, headers: { 'User-Agent' => 'EBWiki photo finder' })
           .to_return(status: 200, body: '{"query":{}}')

    expect(client.get_json(url, action: 'query')).to eq('query' => {})
    expect(stub).to have_been_requested
  end

  it 'waits at most eight seconds to connect and to read' do
    http = Net::HTTP.new('commons.wikimedia.org', 443)
    allow(Net::HTTP).to receive(:new).and_return(http)
    stub_request(:get, url).with(query: { action: 'query' }).to_return(status: 200, body: '{}')

    client.get_json(url, action: 'query')

    expect([http.open_timeout, http.read_timeout]).to eq([8, 8])
  end

  it 'reports a non-success status as a request error' do
    stub_request(:get, url).with(query: { action: 'query' }).to_return(status: 503, body: '')

    expect { client.get_json(url, action: 'query') }
      .to raise_error(FriendlyPhotos::RequestError, 'http_503')
  end

  it 'reports a network failure without its message' do
    stub_request(:get, url).with(query: { action: 'query' }).to_raise(SocketError.new('getaddrinfo: secret'))

    expect { client.get_json(url, action: 'query') }
      .to raise_error(FriendlyPhotos::RequestError, 'network_error')
  end

  context 'with retries' do
    subject(:client) { described_class.new(user_agent: 'EBWiki photo finder', retries: 2, sleeper: sleeper) }

    let(:waits) { [] }
    let(:sleeper) { ->(seconds) { waits << seconds } }

    it 'tries again after a busy reply and returns the later answer' do
      stub_request(:get, url).with(query: { action: 'query' })
                             .to_return({ status: 429, body: '' }, { status: 200, body: '{"ok":true}' })

      expect(client.get_json(url, action: 'query')).to eq('ok' => true)
      expect(waits).to eq([2])
    end

    it 'waits as long as Retry-After asks, up to thirty seconds' do
      stub_request(:get, url).with(query: { action: 'query' })
                             .to_return({ status: 503, headers: { 'Retry-After' => '7' } },
                                        { status: 503, headers: { 'Retry-After' => '300' } },
                                        { status: 200, body: '{}' })

      client.get_json(url, action: 'query')

      expect(waits).to eq([7, 30])
    end

    it 'gives up after the last retry with the status as the error' do
      stub = stub_request(:get, url).with(query: { action: 'query' }).to_return(status: 429, body: '')

      expect { client.get_json(url, action: 'query') }
        .to raise_error(FriendlyPhotos::RequestError, 'http_429')
      expect(stub).to have_been_requested.times(3)
    end

    it 'tries again after a network failure' do
      stub_request(:get, url).with(query: { action: 'query' })
                             .to_raise(SocketError.new('down')).then.to_return(status: 200, body: '{}')

      expect(client.get_json(url, action: 'query')).to eq({})
    end

    it 'does not retry a reply that will not change, such as 404' do
      stub = stub_request(:get, url).with(query: { action: 'query' }).to_return(status: 404, body: '')

      expect { client.get_json(url, action: 'query') }
        .to raise_error(FriendlyPhotos::RequestError, 'http_404')
      expect(stub).to have_been_requested.once
      expect(waits).to be_empty
    end
  end
end
