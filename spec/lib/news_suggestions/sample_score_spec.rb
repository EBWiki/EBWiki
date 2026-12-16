# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::SampleScore do
  subject(:score) { described_class.new }

  def suggestion(url)
    NewsSuggestions::Ranker::Suggestion.new(
      candidate: NewsSuggestions::Candidate.from_h(url: url, title: 'Title'), points: 80, reasons: []
    )
  end

  def report(*statuses)
    results = statuses.map do |status|
      case status
      when :ok then NewsSuggestions::FetchResult.ok('q', [])
      when :throttled then NewsSuggestions::FetchResult.throttled('q', 5)
      when :failed then NewsSuggestions::FetchResult.failed('q', 'network')
      end
    end
    NewsSuggestions::Fetcher::Report.new(candidates: [], results: results)
  end

  # A case whose search answered, with `relevant` relevant and `irrelevant`
  # irrelevant suggestions, each judged.
  def judged_case(id, relevant:, irrelevant: 0, statuses: [:ok])
    urls = Array.new(relevant + irrelevant) { |i| "https://news.example/#{id}/#{i}" }
    judgments = urls.each_with_index.to_h { |url, i| [url, i < relevant] }
    described_class::Entry.new(case_id: id, report: report(*statuses),
                               suggestions: urls.map { |url| suggestion(url) }, judgments: judgments)
  end

  def passing_sample
    Array.new(20) { |id| judged_case(id, relevant: 1) }
  end

  it 'is ready when 20 answered cases give at least 80% relevant suggestions' do
    sample = Array.new(16) { |id| judged_case(id, relevant: 1) } +
             Array.new(4) { |i| judged_case(16 + i, relevant: 0, irrelevant: 1) }

    result = score.call(sample)

    expect(result).to be_ready
    expect([result.shown, result.relevant, result.relevant_share]).to eq([20, 16, Rational(4, 5)])
  end

  it 'is not ready just below the 80% bar' do
    sample = Array.new(15) { |id| judged_case(id, relevant: 1) } +
             Array.new(5) { |i| judged_case(15 + i, relevant: 0, irrelevant: 1) }

    result = score.call(sample)

    expect(result).not_to be_ready
    expect(result.problems).to eq(['15 of 20 suggestions were relevant (75%); it needs 80%'])
  end

  it 'does not pass a run where most searches were throttled, however good the few hits are' do
    sample = Array.new(3) { |id| judged_case(id, relevant: 3) } +
             Array.new(17) { |i| judged_case(3 + i, relevant: 0, statuses: %i[ok throttled]) }

    result = score.call(sample)

    expect(result.relevant_share).to eq(1)
    expect(result.throttled).to eq(17)
    expect(result.problems).to eq(
      ['only 3 of 20 searches fully answered; at least 90% must',
       '9 suggestions were judged; it needs at least 20']
    )
  end

  it 'counts suggestions only from cases whose search fully answered' do
    sample = passing_sample.first(19) + [judged_case(19, relevant: 0, irrelevant: 3, statuses: %i[ok failed])]

    result = score.call(sample)

    expect([result.answered, result.failed, result.shown, result.relevant]).to eq([19, 1, 19, 19])
  end

  it 'reports answered cases with no suggestions separately' do
    sample = passing_sample.first(18) + Array.new(2) { |i| judged_case(18 + i, relevant: 0) }

    result = score.call(sample)

    expect(result.no_results).to eq(2)
    expect(result.problems).to eq(['18 suggestions were judged; it needs at least 20'])
  end

  it 'refuses a sample with an unjudged suggestion' do
    entry = judged_case(0, relevant: 2)
    unjudged = entry.with(judgments: entry.judgments.first(1).to_h)

    result = score.call(passing_sample.drop(1) + [unjudged])

    expect(result.unjudged).to eq(1)
    expect(result.problems).to eq(['shown suggestions with no judgment: 1'])
  end

  # 15 relevant and 4 irrelevant single-suggestion cases are 15 of 19
  # (79%), below the bar. Each case below would lift the share over 80%
  # only through a suggestion the Ranker never shows.
  def nearly_passing_sample
    Array.new(15) { |id| judged_case(id, relevant: 1) } +
      Array.new(4) { |i| judged_case(15 + i, relevant: 0, irrelevant: 1) }
  end

  def case_showing(id, urls)
    described_class::Entry.new(case_id: id, report: report(:ok),
                               suggestions: urls.map { |url| suggestion(url) },
                               judgments: urls.index_with(true))
  end

  it 'refuses a case that shows a fourth suggestion, so it cannot raise the share' do
    urls = Array.new(4) { |i| "https://news.example/19/#{i}" }

    result = score.call(nearly_passing_sample + [case_showing(19, urls)])

    expect([result.shown, result.relevant]).to eq([23, 19])
    expect(result).not_to be_ready
    expect(result.problems).to eq(['case 19 shows more than 3 suggestions'])
  end

  it 'refuses a case that shows the same article twice, so it cannot raise the share' do
    urls = %w[https://news.example/19/0 https://news.example/19/0#comments https://news.example/19/0]

    result = score.call(nearly_passing_sample + [case_showing(19, urls)])

    expect([result.shown, result.relevant]).to eq([22, 18])
    expect(result).not_to be_ready
    expect(result.problems).to eq(['case 19 shows the same article more than once'])
  end

  it 'accepts a case that shows three different articles' do
    urls = Array.new(3) { |i| "https://news.example/19/#{i}" }

    expect(score.call(nearly_passing_sample + [case_showing(19, urls)])).to be_ready
  end

  it 'refuses a short sample and a repeated case' do
    expect(score.call(passing_sample.first(19)).problems)
      .to include('the sample has 19 cases; it needs 20')
    expect(score.call(passing_sample.first(19) + [judged_case(0, relevant: 1)]).problems)
      .to include('case 0 appears more than once')
  end

  it 'is not ready on an empty sample' do
    result = score.call([])

    expect(result.relevant_share).to be_nil
    expect(result.problems).to eq(
      ['the sample has 0 cases; it needs 20', 'only 0 of 0 searches fully answered; at least 90% must',
       '0 suggestions were judged; it needs at least 20']
    )
  end
end
