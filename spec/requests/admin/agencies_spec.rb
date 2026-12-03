# frozen_string_literal: true

require 'rails_helper'

# Versioning is on so the agency has a PaperTrail version, as it does outside
# tests. The admin pages used to list versions and crash on them.
RSpec.describe 'Admin agencies', type: :request, versioning: true do
  let(:admin) { create(:admin) }
  let!(:agency) { create(:agency) }

  before { sign_in admin }

  it 'gives the agency a version' do
    expect(agency.versions).not_to be_empty
  end

  describe 'GET /admin/agencies/new' do
    it 'renders the new agency form' do
      get new_admin_agency_path

      expect(response).to have_http_status(:ok)
    end
  end

  # Administrate looks records up by id, so these paths use the id, not the slug.
  describe 'GET /admin/agencies/:id' do
    it 'renders the agency page' do
      get admin_agency_path(agency.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agency.name)
    end
  end

  describe 'GET /admin/agencies/:id/edit' do
    it 'renders the edit agency form' do
      get edit_admin_agency_path(agency.id)

      expect(response).to have_http_status(:ok)
    end
  end
end
