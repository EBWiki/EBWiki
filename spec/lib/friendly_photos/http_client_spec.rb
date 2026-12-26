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
end
