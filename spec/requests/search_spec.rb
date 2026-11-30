# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Case search page', type: :request do
  let(:texas) { create(:state_texas) }
  let(:louisiana) { create(:state_louisiana) }
  let!(:houston_case) do
    create(:case, title: 'Police shooting in Houston', city: 'Houston', state: texas,
                  date: 1.week.ago, subjects: [build(:subject, name: 'Jordan Example')])
  end
  let!(:baton_rouge_case) do
    create(:case, title: 'Traffic stop in Baton Rouge', city: 'Baton Rouge', state: louisiana,
                  date: 1.day.ago, subjects: [build(:subject, name: 'Casey Sample')])
  end

  it 'returns matching cases for a text query' do
    get '/search', params: { query: 'Houston' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(houston_case.title)
    expect(response.body).not_to include(baton_rouge_case.title)
    expect(response.body).to include('has returned 1 result')
  end

  it 'lists every case when the query is blank' do
    get '/search', params: { query: '' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(houston_case.title, baton_rouge_case.title)
  end

  it 'limits results to the chosen state' do
    get '/search', params: { query: '*', state_id: louisiana.id }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(baton_rouge_case.title)
    expect(response.body).not_to include(houston_case.title)
  end

  it 'reports zero results when nothing matches' do
    get '/search', params: { query: 'nonexistentxyz' }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('has returned 0 results')
  end
end
