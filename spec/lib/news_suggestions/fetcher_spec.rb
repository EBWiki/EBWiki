# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Fetcher do
  let(:profile) do
    NewsSuggestions::CaseProfile.new(
      case_id: 1, names: ['Tamir Rice', 'Second Name'], city: 'Cleveland', state_name: 'Ohio',
      incident_date: Date.new(2014, 11, 22), agency_names: [], linked_url_keys: []
    )
  end

  def candidate(url)
    NewsSuggestions::Candidate.from_h(url: url, title: 'Title')
  end

  # A stand-in source that answers each phrase from a table.
  def source_for(answers)
    Class.new do
      define_method(:queries) { @queries ||= [] }
      define_method(:call) do |query|
        queries << query
        answers.fetch(query)
      end
    end.new
  end

  it 'asks the source about each phrase and keeps each article once' do
    source = source_for(
      '"Tamir Rice" Cleveland' => NewsSuggestions::FetchResult.ok(
        '"Tamir Rice" Cleveland', [candidate('https://a.example/1'), candidate('https://b.example/2')]
      ),
      '"Second Name" Cleveland' => NewsSuggestions::FetchResult.ok(
        '"Second Name" Cleveland', [candidate('https://www.a.example/1/')]
      )
    )

    report = described_class.new(source: source).call(profile)

    expect(source.queries).to eq(['"Tamir Rice" Cleveland', '"Second Name" Cleveland'])
    expect(report.candidates.map(&:url)).to eq(%w[https://a.example/1 https://b.example/2])
    expect(report.complete?).to be(true)
  end

  it 'says which phrases were throttled or failed, so no results is not assumed' do
    source = source_for(
      '"Tamir Rice" Cleveland' => NewsSuggestions::FetchResult.throttled('"Tamir Rice" Cleveland', 5),
      '"Second Name" Cleveland' => NewsSuggestions::FetchResult.failed('"Second Name" Cleveland',
                                                                       'HTTP 500')
    )

    report = described_class.new(source: source).call(profile)

    expect(report.candidates).to eq([])
    expect(report.complete?).to be(false)
    expect(report.throttled.map(&:retry_after)).to eq([5])
    expect(report.failed.map(&:error)).to eq(['HTTP 500'])
  end
end
