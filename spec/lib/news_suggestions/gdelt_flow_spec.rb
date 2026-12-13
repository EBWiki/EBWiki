# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Integration, end to end below the UI: a saved case, its search phrase sent
# to GDELT through the real HTTP client (answered by WebMock from the sample
# reply), and the Ranker's suggestions. No live network and no writes.
RSpec.describe 'News suggestions from GDELT for a saved case' do
  let(:state) { create(:state_texas) }
  let(:kase) do
    create(:case, title: 'Jordan Example', city: 'Houston', state: state, date: Date.new(2019, 6, 1),
                  subjects: [build(:subject, name: 'Jordan Example')],
                  links: [build(:link, url: 'https://www.houston.example/jordan-example/')])
  end
  let(:sample) { Rails.root.join('spec/fixtures/news_suggestions/gdelt_artlist_sample.json').read }
  let(:source) do
    NewsSuggestions::Gdelt::Source.new(pacer: NewsSuggestions::Gdelt::Pacer.new(sleeper: ->(_) {}))
  end
  let(:gdelt_search) do
    stub_request(:get, NewsSuggestions::Gdelt::Request::ENDPOINT)
      .with(query: hash_including('query' => '"Jordan Example" Houston', 'mode' => 'artlist'))
  end

  def suggestions_for(kase)
    profile = NewsSuggestions::CaseProfile.from_case(kase.reload)
    report = NewsSuggestions::Fetcher.new(source: source).call(profile)
    [report, NewsSuggestions::Ranker.new.call(profile, report.candidates)]
  end

  it 'turns a GDELT reply into ranked suggestions for the case' do
    gdelt_search.to_return(status: 200, body: sample, headers: { 'Content-Type' => 'application/json' })

    report, suggestions = suggestions_for(kase)

    expect(report.complete?).to be(true)
    expect(suggestions.map { |s| s.candidate.url })
      .to eq(['https://news.example/2026/12/jordan-example-inquest'])
    expect(suggestions.first.reasons).to include('city: Houston')
    expect(kase.reload.links.count).to eq(1)
  end

  it 'reports a throttled search instead of an empty answer' do
    gdelt_search.to_return(status: 429, body: 'Please limit requests to one every 5 seconds')

    report, suggestions = suggestions_for(kase)

    expect(suggestions).to eq([])
    expect(report.complete?).to be(false)
    expect(report.throttled.size).to eq(1)
  end
end
