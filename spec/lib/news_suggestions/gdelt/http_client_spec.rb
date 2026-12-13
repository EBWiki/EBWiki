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
end
