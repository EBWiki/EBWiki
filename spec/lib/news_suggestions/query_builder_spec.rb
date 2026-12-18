# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::QueryBuilder do
  def profile(names:, city: 'Cleveland')
    NewsSuggestions::CaseProfile.new(
      case_id: 1, names: names, city: city, state_name: 'Ohio',
      incident_date: nil, agency_names: [], linked_url_keys: []
    )
  end

  it 'quotes each name and adds the city' do
    expect(described_class.new.call(profile(names: ['Tamir Rice'])))
      .to eq(['"Tamir Rice" Cleveland'])
  end

  it 'keeps a nickname in the same quoted phrase as the rest of the name' do
    expect(described_class.new.call(profile(names: ['John "Jack" Smith'])))
      .to eq(['"John Jack Smith" Cleveland'])
  end

  it 'uses "police" when the case has no city' do
    expect(described_class.new.call(profile(names: ['Tamir Rice'], city: '')))
      .to eq(['"Tamir Rice" police'])
  end

  it 'builds at most three queries for cases with many names' do
    names = %w[A B C D E].map { |letter| "Person #{letter}" }
    expect(described_class.new.call(profile(names: names)).size).to eq(3)
  end
end
