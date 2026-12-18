# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Candidate do
  describe '.from_h' do
    it 'accepts string or symbol keys and parses the date' do
      candidate = described_class.from_h(
        'url' => ' https://example.com/a ', 'title' => 'Title', 'snippet' => nil,
        'published_on' => '2014-11-24', 'source' => 'gdelt'
      )

      expect(candidate).to have_attributes(
        url: 'https://example.com/a', title: 'Title', snippet: '',
        published_on: Date.new(2014, 11, 24), source: 'gdelt'
      )
    end

    it 'ignores extra keys of any type' do
      candidate = described_class.from_h(42 => 'metadata', 'url' => 'https://example.com/a', title: 'Title')

      expect(candidate).to have_attributes(url: 'https://example.com/a', title: 'Title')
    end

    it 'leaves an unreadable date empty instead of failing' do
      expect(described_class.from_h(url: 'https://example.com', published_on: 'soon').published_on)
        .to be_nil
    end

    it 'leaves a publication date without a year or day empty' do
      ['Nov 24', 'November 2014', '2026-11'].each do |partial_date|
        expect(described_class.from_h(published_on: partial_date).published_on).to be_nil
      end
    end

    it 'keeps a complete publication date written with a month name' do
      expect(described_class.from_h(published_on: 'November 24, 2014').published_on)
        .to eq(Date.new(2014, 11, 24))
    end

    it 'leaves an overlong publication date empty' do
      expect(described_class.from_h(published_on: 'x' * 129).published_on).to be_nil
    end

    it 'turns a DateTime into a plain date, so day counts are whole days' do
      date_time = DateTime.new(2014, 11, 21, 23, 30)
      published_on = described_class.from_h(url: 'https://example.com', published_on: date_time).published_on

      expect(published_on).to eq(Date.new(2014, 11, 21))
      expect(published_on).not_to be_a(DateTime)
    end

    it 'accepts a time and keeps its date' do
      time = Time.utc(2015, 1, 2, 23, 0)
      expect(described_class.from_h(url: 'https://example.com', published_on: time).published_on)
        .to eq(Date.new(2015, 1, 2))
    end
  end
end
