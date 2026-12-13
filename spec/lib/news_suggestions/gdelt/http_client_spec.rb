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
    expect(connection).to have_attributes(open_timeout: 10, read_timeout: 10, use_ssl?: true)
  end
end
