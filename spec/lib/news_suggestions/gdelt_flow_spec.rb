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
    NewsSuggestions::Gdelt::Source.new(pacer: NewsSuggestions::Gdelt::Pacer.new(waiter: ->(*) {}))
  end
  # A pacer on a fake clock: each wait moves the clock on instead of sleeping,
  # so repeated searches keep their spacing without slowing the suite.
  let(:paced_source) do
    now = 0.0
    pacer = NewsSuggestions::Gdelt::Pacer.new(clock: -> { now }, waiter: ->(_, _, delay) { now += delay })
    NewsSuggestions::Gdelt::Source.new(pacer: pacer)
  end
  let(:gdelt_search) do
    stub_request(:get, NewsSuggestions::Gdelt::Request::ENDPOINT)
      .with(query: hash_including('query' => '"Jordan Example" Houston', 'mode' => 'artlist'))
  end

  def suggestions_for(kase, via: source)
    profile = NewsSuggestions::CaseProfile.from_case(kase.reload)
    report = NewsSuggestions::Fetcher.new(source: via).call(profile)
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

  it 'creates no link anywhere, however often it runs' do
    gdelt_search.to_return(status: 200, body: sample, headers: { 'Content-Type' => 'application/json' })
    kase

    expect { 2.times { suggestions_for(kase, via: paced_source) } }.not_to change(Link, :count)
    expect(kase.reload.links.map(&:url)).to eq(['https://www.houston.example/jordan-example/'])
  end

  it 'feeds the sample score: a throttled case does not count as answered' do
    gdelt_search.to_return(status: 200, body: sample, headers: { 'Content-Type' => 'application/json' })
                .then.to_return(status: 429, body: 'Please limit requests to one every 5 seconds')
    entries = 2.times.map do |i|
      report, suggestions = suggestions_for(kase, via: paced_source)
      judgments = suggestions.to_h { |s| [s.candidate.url, true] }
      NewsSuggestions::SampleScore::Entry.new(case_id: i, report: report, suggestions: suggestions,
                                              judgments: judgments)
    end

    result = NewsSuggestions::SampleScore.new.call(entries)

    expect([result.answered, result.throttled, result.shown, result.relevant]).to eq([1, 1, 1, 1])
    expect(result).not_to be_ready
  end

  it 'reports a throttled search instead of an empty answer' do
    gdelt_search.to_return(status: 429, body: 'Please limit requests to one every 5 seconds')

    report, suggestions = suggestions_for(kase)

    expect(suggestions).to eq([])
    expect(report.complete?).to be(false)
    expect(report.throttled.size).to eq(1)
  end
end
