# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin agencies', type: :request do
  let(:admin) { create(:admin) }
  let(:agency) { create(:agency) }

  before { sign_in admin }

  describe 'GET /admin/agencies/new' do
    it 'renders the new agency form' do
      get new_admin_agency_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /admin/agencies/:id' do
    it 'renders the agency page' do
      get admin_agency_path(agency)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agency.name)
    end
  end

  describe 'GET /admin/agencies/:id/edit' do
    it 'renders the edit agency form' do
      get edit_admin_agency_path(agency)

      expect(response).to have_http_status(:ok)
    end
  end
end
