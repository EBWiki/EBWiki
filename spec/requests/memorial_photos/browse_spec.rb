# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Memorial photos browse', type: :request do
  let(:state) { create(:state, name: 'Texas', ansi_code: 'TX') }

  before do
    create(:case, :memorial_photo_shown,
           title: 'Jordan Ellis',
           city: 'Houston',
           date: Date.new(2020, 6, 1),
           state: state)
    create(:case, :memorial_photo_shown, title: 'Other Person', state: create(:state))
  end

  it 'filters by name, state, city, year range, and agency' do
    matching_case = Case.find_by!(title: 'Jordan Ellis')
    agency = create(:agency, name: 'Houston PD', state: state)
    matching_case.agencies << agency

    get memorial_photos_path, params: {
      name: 'Jordan',
      state_id: state.id,
      city: 'Houston',
      year_from: 2020,
      year_to: 2020,
      agency_id: agency.id
    }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Jordan Ellis')
    expect(response.body).not_to include('Other Person')
  end

  it 'searches case text with full-text and trigram' do
    Case.find_by!(title: 'Jordan Ellis').update!(overview: 'Unique memorial phrase alpha-zeta')

    get memorial_photos_path, params: { q: 'alpha-zeta' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Jordan Ellis')
  end

  it 'shows an empty state with a clear-filters control' do
    get memorial_photos_path, params: { city: 'NoSuchCity' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('No cases match these filters')
    expect(response.body).to include('Clear filters')
  end

  it 'renders a neutral name card for a case with no photo' do
    create(:case, title: 'No Photo Person', city: 'Houston', state: state)

    get memorial_photos_path, params: { name: 'No Photo' }

    expect(response).to have_http_status(:ok)
    card = Nokogiri::HTML(response.body).css('article').find { |a| a.text.include?('No Photo Person') }
    expect(card).to be_present
    expect(card.at_css('.memorial-photos__name-card')).to be_present
    expect(card.at_css('img')).to be_nil
  end

  it 'renders a neutral name card and no credit when the photo is hidden' do
    create(:case, :memorial_photo_shown, title: 'Hidden Photo Person', photo_status: 'hidden',
                                         photo_url: 'https://example.com/hidden-photo.jpg',
                                         city: 'Houston', state: state)

    get memorial_photos_path, params: { name: 'Hidden Photo' }

    expect(response.body).to include('Hidden Photo Person')
    expect(response.body).not_to include('hidden-photo.jpg')
    expect(response.body).not_to include('Example Archive')
  end

  it 'points every card label at a title that is on the page' do
    create(:case, title: 'Name Card Person', city: 'Houston', state: state)

    get memorial_photos_path

    page = Nokogiri::HTML(response.body)
    labels = page.css('article[aria-labelledby]').map { |article| article['aria-labelledby'] }
    expect(labels.size).to be >= 3
    expect(labels).to all(satisfy { |id| page.at_css("##{id}").present? })
  end

  it 'does not log what was typed into the free-text filters' do
    allow(Rails.logger).to receive(:info).and_call_original

    get memorial_photos_path, params: { q: 'secret-search-text', name: 'Jordan', city: 'Houston' }

    expect(Rails.logger).to have_received(:info).with(
      hash_including(event: 'memorial_photo_grid.query',
                     filters: hash_including(query_given: true, name_given: true, city_given: true))
    )
    expect(Rails.logger).not_to have_received(:info).with(
      hash_including(filters: hash_including(q: anything))
    )
  end

  it 'renders a neutral name card when the photo is removed' do
    create(:case, :memorial_photo_removed,
           title: 'Removed Case Name',
           city: 'Houston',
           state: state)

    get memorial_photos_path, params: { name: 'Removed' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Removed Case Name')
    expect(response.body).not_to include('removed-photo.jpg')
  end
end
