# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Request do
  def params(url)
    Rack::Utils.parse_query(URI.parse(url).query)
  end

  it 'asks GDELT for a newest-first JSON article list' do
    url = described_class.new.url('"Tamir Rice" Cleveland')

    expect(url).to start_with('https://api.gdeltproject.org/api/v2/doc/doc?')
    expect(params(url)).to eq(
      'query' => '"Tamir Rice" Cleveland', 'mode' => 'artlist', 'format' => 'json',
      'sort' => 'DateDesc', 'maxrecords' => '25', 'timespan' => '3months'
    )
  end

  it 'keeps the record count within what GDELT allows' do
    expect(params(described_class.new(max_records: 1000).url('x'))['maxrecords']).to eq('250')
    expect(params(described_class.new(max_records: 0).url('x'))['maxrecords']).to eq('1')
  end

  it 'squeezes spaces and refuses a blank phrase' do
    expect(params(described_class.new.url("  a \n b "))['query']).to eq('a b')
    expect { described_class.new.url('  ') }.to raise_error(ArgumentError, /blank/)
  end
end
