# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Ranker do
  let(:profile) do
    NewsSuggestions::CaseProfile.new(
      case_id: 1, names: ['Tamir Rice'], city: 'Cleveland', state_name: 'Ohio',
      incident_date: Date.new(2014, 11, 22), agency_names: [],
      linked_url_keys: ['already.example/story']
    )
  end

  def candidate(url, title, published_on = '2014-11-25')
    NewsSuggestions::Candidate.from_h(url: url, title: title, published_on: published_on)
  end

  it 'ranks full-name matches by score and keeps the reasons' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot'),
      candidate('https://b.example/2', 'Tamir Rice shot in Cleveland, Ohio')
    ])

    expect(suggestions.map { |s| s.candidate.url }).to eq(%w[https://b.example/2 https://a.example/1])
    expect(suggestions.first.points).to eq(70)
    expect(suggestions.first.reasons).to include('city: Cleveland')
  end

  it 'drops articles the case already links, in any form of the address' do
    suggestions = described_class.new.call(profile, [
      candidate('https://www.already.example/story/?utm_source=feed', 'Tamir Rice shot in Cleveland')
    ])

    expect(suggestions).to be_empty
  end

  it 'keeps one suggestion for duplicate addresses' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot in Cleveland'),
      candidate('http://www.a.example/1/', 'Tamir Rice shot in Cleveland')
    ])

    expect(suggestions.size).to eq(1)
  end

  it 'never suggests an article without the full name, however many other details match' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Rice family in Cleveland, Ohio')
    ])

    expect(suggestions).to be_empty
  end

  it 'still suggests a full match dated one day before the incident' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot in Cleveland, Ohio', '2014-11-21')
    ])

    expect(suggestions.map(&:points)).to eq([60])
  end

  it 'leaves out low scores and invalid addresses' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice', '2013-01-01'),
      candidate('not a url', 'Tamir Rice shot in Cleveland')
    ])

    expect(suggestions).to be_empty
  end

  it 'returns at most the limit, newest first on equal scores' do
    candidates = (1..5).map do |day|
      candidate("https://a.example/#{day}", 'Tamir Rice shot in Cleveland', "2014-12-0#{day}")
    end

    suggestions = described_class.new(limit: 2).call(profile, candidates)

    expect(suggestions.map { |s| s.candidate.url }).to eq(%w[https://a.example/5 https://a.example/4])
  end
end
