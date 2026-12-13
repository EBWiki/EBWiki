# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Parser do
  subject(:parser) { described_class.new }

  let(:sample) { Rails.root.join('spec/fixtures/news_suggestions/gdelt_artlist_sample.json').read }

  def body(articles)
    { articles: articles }.to_json
  end

  it 'reads the URL and title without treating discovery as publication' do
    candidates = parser.call(sample)

    expect(candidates.map(&:url)).to eq(%w[https://news.example/2026/12/jordan-example-inquest
                                           https://other.example/story?id=7])
    expect(candidates.first).to have_attributes(
      title: 'Jordan Example inquest opens in Houston', snippet: '',
      published_on: nil, source: 'gdelt'
    )
  end

  it 'treats the empty object GDELT sends for no results as no candidates' do
    expect(parser.call('{}')).to eq([])
  end

  it 'treats an empty articles list as no candidates' do
    expect(parser.call(body([]))).to eq([])
  end

  it 'refuses an articles value that is not a list' do
    expect { parser.call({ articles: 'none' }.to_json) }
      .to raise_error(described_class::Error, /articles list/)
  end

  it 'refuses an object with other keys and no articles, such as an error reply' do
    expect { parser.call({ error: 'query too short' }.to_json) }
      .to raise_error(described_class::Error, /articles list/)
  end

  it 'distinguishes a wholly unusable list from a search with no matches' do
    expect { parser.call(body([{ title: 'Missing link' }, nil])) }
      .to raise_error(described_class::Error, /no usable articles/)
  end

  it 'skips articles with no title, no web address, or that are not objects' do
    candidates = parser.call(body([
      { url: 'https://a.example/1', title: '' },
      { url: 'ftp://a.example/2', title: 'Not a web address' },
      { title: 'No address' },
      'just a string',
      { url: 'https://a.example/3', title: 'Kept' }
    ]))

    expect(candidates.map(&:url)).to eq(['https://a.example/3'])
  end

  it 'ignores missing and alternate observation dates' do
    candidates = parser.call(body([
      { url: 'https://a.example/1', title: 'Bad day', seendate: '20261399T000000Z' },
      { url: 'https://a.example/2', title: 'No date' },
      { url: 'https://a.example/3', title: 'Other form', seendate: '2026-12-01' }
    ]))

    expect(candidates.map(&:published_on)).to eq([nil, nil, nil])
  end

  it 'refuses the plain-text rate-limit reply instead of reading it as no results' do
    expect { parser.call('Please limit requests to one every 5 seconds') }
      .to raise_error(described_class::Error, /not JSON/)
  end

  it 'does not copy reply text into its error message' do
    expect { parser.call('{"articles": [secret-reply-text') }
      .to raise_error(described_class::Error) { |error| expect(error.message).to eq('not JSON') }
  end

  it 'keeps no JSON error as the cause, since it can quote the reply' do
    expect { parser.call('{"articles": [secret-reply-text') }
      .to raise_error(described_class::Error) { |error| expect(error.cause).to be_nil }
  end

  it 'refuses JSON that is not an object' do
    expect { parser.call('[]') }.to raise_error(described_class::Error, /JSON object/)
  end
end
