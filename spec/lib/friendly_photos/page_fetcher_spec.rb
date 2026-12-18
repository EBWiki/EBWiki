# frozen_string_literal: true

require 'rails_helper'
require_relative 'news_photo_helpers'

RSpec.describe FriendlyPhotos::PageFetcher do
  subject(:fetcher) { described_class.new(user_agent: 'EBWiki photo finder', retries: 1, sleeper: sleeper) }

  let(:waits) { [] }
  let(:sleeper) { ->(seconds) { waits << seconds } }
  let(:url) { 'https://news.example.com/jane' }
  let(:html) { { 'Content-Type' => 'text/html; charset=utf-8' } }

  it 'returns the page text and sends the user agent' do
    stub = stub_request(:get, url).with(headers: { 'User-Agent' => 'EBWiki photo finder' })
                                  .to_return(status: 200, body: '<html>hi</html>', headers: html)

    page = fetcher.get(url)

    expect([page.url, page.body]).to eq([url, '<html>hi</html>'])
    expect(stub).to have_been_requested
  end

  it 'follows a redirect and keeps the final address' do
    stub_request(:get, url).to_return(status: 301, headers: { 'Location' => '/jane-doe' })
    stub_request(:get, 'https://news.example.com/jane-doe').to_return(status: 200, body: 'ok', headers: html)

    expect(fetcher.get(url).url).to eq('https://news.example.com/jane-doe')
  end

  it 'gives up after too many redirects' do
    stub_request(:get, url).to_return(status: 302, headers: { 'Location' => url })

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'too_many_redirects')
  end

  it 'refuses a redirect into a private network' do
    stub_request(:get, url).to_return(status: 302, headers: { 'Location' => 'http://169.254.169.254/latest' })

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'blocked_address')
  end

  it 'refuses private and local addresses without asking them' do
    ['http://127.0.0.1/', 'http://10.0.0.5/x', 'http://localhost:3000/', 'http://[::1]/', 'ftp://news.example.com/']
      .each do |address|
        expect { fetcher.get(address) }.to raise_error(FriendlyPhotos::RequestError, 'blocked_address')
      end
  end

  it 'reports a missing page by its status, without retrying' do
    stub_request(:get, url).to_return(status: 404)

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'http_404')
    expect(waits).to be_empty
  end

  it 'tries once more after a busy reply' do
    stub_request(:get, url).to_return({ status: 503 }, { status: 200, body: 'ok', headers: html })

    expect(fetcher.get(url).body).to eq('ok')
    expect(waits).to eq([2])
  end

  it 'reports a network failure without its message' do
    stub_request(:get, url).to_raise(SocketError.new('getaddrinfo: secret'))

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'network_error')
  end

  it 'refuses something that is not a web page' do
    stub_request(:get, url).to_return(status: 200, body: '%PDF', headers: { 'Content-Type' => 'application/pdf' })

    expect { fetcher.get(url) }.to raise_error(FriendlyPhotos::RequestError, 'not_html')
  end

  it 'keeps at most two megabytes of a page' do
    stub_request(:get, url).to_return(status: 200, body: 'a' * 2_500_000, headers: html)

    expect(fetcher.get(url).body.bytesize).to eq(described_class::MAX_BYTES)
  end

  it 'reads the page in the charset the server names' do
    stub_request(:get, url).to_return(status: 200, body: "Jos\xE9".b,
                                      headers: { 'Content-Type' => 'text/html; charset=ISO-8859-1' })

    expect(fetcher.get(url).body).to eq('José')
  end

  it 'replaces bytes that are not valid in the charset' do
    stub_request(:get, url).to_return(status: 200, body: "ok \xFF".b, headers: html)

    body = fetcher.get(url).body
    expect([body, body.valid_encoding?]).to eq(['ok ?', true])
  end
end
