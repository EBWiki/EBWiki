# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Integration: reads a saved case through its associations, then ranks
# candidates against it end to end.
RSpec.describe NewsSuggestions::CaseProfile do
  let(:state) { create(:state_ohio) }
  let(:agency) { create(:agency, name: 'Cleveland Division of Police', state: state) }
  let(:kase) do
    create(:case, title: 'Tamir Rice', city: 'Cleveland', state: state, date: Date.new(2014, 11, 22),
                  subjects: [build(:subject, name: 'Tamir Rice')],
                  links: [build(:link, url: 'https://www.cleveland.example/rice-shooting/')])
  end

  before { create(:case_agency, case: kase, agency: agency) }

  describe '.from_case' do
    it 'reads names, place, date, agencies and existing links from the case' do
      profile = described_class.from_case(kase.reload)

      expect(profile).to have_attributes(
        case_id: kase.id, names: ['Tamir Rice'], city: 'Cleveland', state_name: 'Ohio',
        incident_date: Date.new(2014, 11, 22), agency_names: ['Cleveland Division of Police'],
        linked_url_keys: ['cleveland.example/rice-shooting']
      )
    end

    it 'falls back to the case title when the case has no subjects' do
      kase.subjects.destroy_all

      expect(described_class.from_case(kase.reload).names).to eq(['Tamir Rice'])
    end
  end

  it 'ranks candidates for a saved case and skips the source it already cites' do
    candidates = [
      { url: 'https://cleveland.example/rice-shooting', title: 'Tamir Rice shot in Cleveland',
        published_on: '2014-11-23' },
      { url: 'https://news.example/grand-jury', title: 'Grand jury hears Tamir Rice case',
        snippet: 'Cleveland Division of Police officers', published_on: '2015-10-10' },
      { url: 'https://news.example/other', title: 'Rice prices rise', published_on: '2015-01-01' }
    ].map { |attrs| NewsSuggestions::Candidate.from_h(attrs) }

    suggestions = NewsSuggestions::Ranker.new.call(described_class.from_case(kase.reload), candidates)

    expect(suggestions.map { |s| s.candidate.url }).to eq(['https://news.example/grand-jury'])
    expect(suggestions.first.reasons).to include('agency: Cleveland Division of Police')
  end
end
