# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Source do
  let(:response_class) { NewsSuggestions::Gdelt::HttpClient::Response }
  let(:calls) { [] }
  let(:pacer) { instance_double(NewsSuggestions::Gdelt::Pacer) }
  let(:http) { instance_double(NewsSuggestions::Gdelt::HttpClient) }
  let(:source) { described_class.new(http: http, pacer: pacer) }
  let(:article_body) do
    { articles: [{ url: 'https://a.example/1', title: 'Story', seendate: '20261201T000000Z' }] }.to_json
  end

  def reply(code, body, headers = {})
    response_class.new(code: code, body: body, headers: headers)
  end

  before { allow(pacer).to receive(:wait) { calls << :wait } }

  it 'returns the candidates from a 200 reply, after waiting its turn' do
    allow(http).to receive(:get) do |url|
      calls << url
      reply(200, article_body)
    end

    result = source.call('"A B" C')

    expect(calls.first).to eq(:wait)
    expect(calls.last).to include('query=%22A+B%22+C')
    expect(result).to have_attributes(status: :ok, query: '"A B" C', error: nil)
    expect(result.candidates.map(&:url)).to eq(['https://a.example/1'])
  end

  it 'reports an empty object as an answered search with no candidates' do
    allow(http).to receive(:get).and_return(reply(200, '{}'))

    expect(source.call('x')).to have_attributes(status: :ok, candidates: [])
  end

  it 'reports a 429 as throttled, not as no results, without parsing the text body' do
    allow(http).to receive(:get)
      .and_return(reply(429, 'Please limit requests to one every 5 seconds'))

    result = source.call('x')

    expect(result).to have_attributes(status: :throttled, candidates: [], retry_after: 5)
    expect(result.ok?).to be(false)
  end

  it 'uses a Retry-After header when GDELT sends one' do
    allow(http).to receive(:get).and_return(reply(429, 'slow down', 'retry-after' => ['30']))

    expect(source.call('x').retry_after).to eq(30)
  end

  it 'reports other status codes as failed' do
    allow(http).to receive(:get).and_return(reply(500, 'oops'))

    expect(source.call('x')).to have_attributes(status: :failed, error: 'HTTP 500')
  end

  it 'reports a 200 reply that is not a JSON object as failed' do
    allow(http).to receive(:get).and_return(reply(200, '<html>maintenance</html>'))

    expect(source.call('x')).to have_attributes(status: :failed, error: /not JSON/)
  end

  it 'reports network failures as failed instead of raising' do
    allow(http).to receive(:get).and_raise(Net::OpenTimeout, 'execution expired')

    expect(source.call('x')).to have_attributes(status: :failed, error: /Net::OpenTimeout/)
  end
end
