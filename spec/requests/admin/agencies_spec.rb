# frozen_string_literal: true

require 'rails_helper'

# Versioning is on so the agency has a PaperTrail version, as it does outside
# tests. The admin pages used to list versions and crash on them.
RSpec.shared_context 'admin agencies as signed-in admin' do
  let(:admin) { create(:admin) }
  let!(:agency) { create(:agency) }

  before { sign_in admin }
end

RSpec.describe 'Admin agencies', type: :request, versioning: true do
  include_context 'admin agencies as signed-in admin'

  it 'gives the agency a version' do
    expect(agency.versions).not_to be_empty
  end

  describe 'GET /admin/agencies/new' do
    it 'renders the new agency form' do
      get new_admin_agency_path

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET /admin/agencies/:id/edit' do
    it 'renders the edit agency form when the URL uses the slug' do
      get edit_admin_agency_path(agency)

      expect(response).to have_http_status(:ok)
    end

    it 'renders the edit agency form when the URL uses the numeric id' do
      get edit_admin_agency_path(agency.id)

      expect(response).to have_http_status(:ok)
    end
  end
end

RSpec.describe 'Admin agencies show', type: :request, versioning: true do
  include_context 'admin agencies as signed-in admin'

  describe 'GET /admin/agencies/:id' do
    it 'renders the agency page when the URL uses the slug' do
      expect(agency.slug).to be_present

      get admin_agency_path(agency)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agency.name)
    end

    it 'renders the agency page when the URL uses the numeric id' do
      get admin_agency_path(agency.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(agency.name)
    end

    it 'renders the agency with that id when another agency has a numeric slug' do
      target = create(:agency, name: 'Target Agency')
      other = create(:agency, name: 'Other Agency')
      slug = ActiveRecord::Base.connection.quote(target.id.to_s)
      ActiveRecord::Base.connection.execute(
        "UPDATE agencies SET slug = #{slug} WHERE id = #{other.id}"
      )

      get admin_agency_path(target.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(target.name)
      expect(response.body).not_to include(other.name)
    end
  end
end

RSpec.describe 'Admin agencies create', type: :request, versioning: true do
  include_context 'admin agencies as signed-in admin'

  describe 'POST /admin/agencies' do
    let(:state) { create(:state) }

    it 'redirects to the show page using the slug' do
      post admin_agencies_path, params: {
        agency: { name: 'Slugged Admin Agency', state_id: state.id }
      }

      created = Agency.find_by!(name: 'Slugged Admin Agency')
      expect(created.slug).to be_present
      expect(response).to redirect_to(admin_agency_path(created))
      follow_redirect!
      expect(response).to have_http_status(:ok)
    end
  end
end
