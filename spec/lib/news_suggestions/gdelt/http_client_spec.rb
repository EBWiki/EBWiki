# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Integration: the real Net::HTTP client against WebMock, no live network.
RSpec.describe NewsSuggestions::Gdelt::HttpClient do
  let(:url) { 'https://api.gdeltproject.org/api/v2/doc/doc?query=x&mode=artlist' }

  it 'returns the status code, body and lowercase headers' do
    stub_request(:get, url).to_return(status: 429, body: 'slow down',
                                      headers: { 'Retry-After' => '7' })

    response = described_class.new.get(url)

    expect(response).to have_attributes(code: 429, body: 'slow down')
    expect(response.headers['retry-after']).to eq(['7'])
  end

  it 'raises network failures for the caller to handle' do
    stub_request(:get, url).to_timeout

    expect { described_class.new.get(url) }.to raise_error(Net::OpenTimeout)
  end

  it 'turns off the automatic retry, so every request goes through the pacer' do
    connection = described_class.new.send(:connection, URI.parse(url))

    expect(connection.max_retries).to eq(0)
    expect(connection.ignore_eof).to be(false)
    expect(connection).to have_attributes(open_timeout: 10, read_timeout: 10, use_ssl?: true)
  end

  it 'stops reading a reply larger than max_bytes' do
    stub_request(:get, url).to_return(status: 200, body: 'x' * 11)

    expect { described_class.new(max_bytes: 10).get(url) }
      .to raise_error(described_class::TooLarge, /10 bytes/)
  end

  it 'gives up on a server that is slow to send its headers, at the deadline' do
    stub_request(:get, url).to_return do
      sleep 2
      { status: 200, body: '{}' }
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    expect { described_class.new(deadline: 0.2).get(url) }
      .to raise_error(described_class::DeadlineExceeded, /0.2s/)
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 1.5
  end

  it 'hands over the status and headers before reading the body' do
    stub_request(:get, url).to_return(status: 429, body: 'x' * 50, headers: { 'Retry-After' => '30' })
    seen = []

    expect { described_class.new(max_bytes: 10).get(url) { |code, headers| seen << [code, headers['retry-after']] } }
      .to raise_error(described_class::TooLarge)
    expect(seen).to eq([[429, ['30']]])
  end

  it 'reads a reply within both limits' do
    stub_request(:get, url).to_return(status: 200, body: '{}')

    expect(described_class.new(max_bytes: 10).get(url)).to have_attributes(code: 200, body: '{}')
  end
end
