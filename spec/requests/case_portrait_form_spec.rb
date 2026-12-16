# frozen_string_literal: true

require 'rails_helper'

# The case edit form has to show the portrait the case page shows, and let an
# editor clear a reviewed photo chosen through the photo finder.
RSpec.describe 'Case edit form portrait', type: :request do
  let(:user) { create(:user) }
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:this_case) do
    create(:case, default_avatar_url: portrait, portrait_creator: 'Jane Photographer',
                  portrait_license: 'CC BY 4.0',
                  portrait_license_url: 'https://creativecommons.org/licenses/by/4.0/')
  end

  before { sign_in user }

  def form_portrait_sources
    Nokogiri::HTML(response.body).css('form.edit_case img.case-form-portrait').map { |img| img['src'] }
  end

  describe 'GET /cases/:slug/edit' do
    it 'shows the reviewed portrait and its credit, as the case page does' do
      get edit_case_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(form_portrait_sources).to eq([portrait])
      credit = Nokogiri::HTML(response.body).at_css('form.edit_case .portrait-credit')
      expect(credit.text).to include('Jane Photographer')
    end

    it 'offers a way to clear the reviewed portrait' do
      get edit_case_path(this_case)

      expect(response.body).to include('name="case[clear_reviewed_portrait]"')
    end

    it 'offers no clear option when the case has no reviewed portrait' do
      plain = create(:case)

      get edit_case_path(plain)

      expect(response.body).not_to include('name="case[clear_reviewed_portrait]"')
      expect(form_portrait_sources).to be_empty
    end
  end

  describe 'PATCH /cases/:slug with clear_reviewed_portrait' do
    def clear(value)
      patch case_path(this_case), params: {
        case: { clear_reviewed_portrait: value, summary: 'Cleared the reviewed photo' }
      }
      Case.find(this_case.id)
    end

    it 'removes the reviewed portrait and its credit' do
      cleared = clear('1')

      expect(response).to be_redirect
      expect(cleared.default_avatar_url).not_to eq(portrait)
      expect(cleared.default_avatar_url).to include('default-user-icon')
      expect(cleared.portrait_attribution).to be_empty
    end

    it 'shows the default icon on the case page and the edit form afterwards' do
      cleared = clear('1')

      get case_path(cleared)
      expect(response.body).not_to include(portrait)
      expect(response.body).to include('default-user-icon')

      get edit_case_path(cleared)
      expect(form_portrait_sources).to be_empty
    end

    it 'keeps the reviewed portrait when the box is left unticked' do
      kept = clear('0')

      expect(kept.default_avatar_url).to eq(portrait)
      expect(kept.portrait_creator).to eq('Jane Photographer')
    end
  end
end
