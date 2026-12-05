# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Integration: reads a saved case through its associations, then ranks
# candidates against it end to end. Houston, Texas has a geocoder stub in
# spec/support/geocoder.rb.
RSpec.describe NewsSuggestions::CaseProfile do
  let(:state) { create(:state_texas) }
  let(:agency) { create(:agency, name: 'Houston Police Department', state: state) }
  let(:kase) do
    create(:case, title: 'Jordan Example', city: 'Houston', state: state, date: Date.new(2019, 6, 1),
                  subjects: [build(:subject, name: 'Jordan Example')],
                  links: [build(:link, url: 'https://www.houston.example/jordan-example/')])
  end

  before { create(:case_agency, case: kase, agency: agency) }

  describe '.from_case' do
    it 'reads names, place, date, agencies and existing links from the case' do
      profile = described_class.from_case(kase.reload)

      expect(profile).to have_attributes(
        case_id: kase.id, names: ['Jordan Example'], city: 'Houston', state_name: 'Texas',
        incident_date: Date.new(2019, 6, 1), agency_names: ['Houston Police Department'],
        linked_url_keys: ['houston.example/jordan-example']
      )
    end

    it 'falls back to the case title when the case has no subjects' do
      kase.subjects.destroy_all

      expect(described_class.from_case(kase.reload).names).to eq(['Jordan Example'])
    end
  end

  it 'ranks candidates for a saved case and skips the source it already cites' do
    candidates = [
      { url: 'https://houston.example/jordan-example', title: 'Jordan Example shot in Houston',
        published_on: '2019-06-02' },
      { url: 'https://news.example/inquest', title: 'Inquest opens for Jordan Example',
        snippet: 'Houston Police Department officers testified', published_on: '2020-03-10' },
      { url: 'https://news.example/other', title: 'Example sentences', published_on: '2019-07-01' }
    ].map { |attrs| NewsSuggestions::Candidate.from_h(attrs) }

    suggestions = NewsSuggestions::Ranker.new.call(described_class.from_case(kase.reload), candidates)

    expect(suggestions.map { |s| s.candidate.url }).to eq(['https://news.example/inquest'])
    expect(suggestions.first.points).to eq(80)
    expect(suggestions.first.reasons).to include('agency: Houston Police Department')
  end
end
