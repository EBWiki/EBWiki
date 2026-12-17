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

  def form
    Nokogiri::HTML(response.body).at_css('form.edit_case')
  end

  def form_portrait_sources
    form.css('img.case-form-portrait').map { |img| img['src'] }
  end

  def label_text_for(input_id)
    form.at_css("label[for='#{input_id}']")&.text.to_s.squish
  end

  describe 'GET /cases/:slug/edit' do
    it 'shows the reviewed portrait and its credit, as the case page does' do
      get edit_case_path(this_case)

      expect(response).to have_http_status(:ok)
      expect(form_portrait_sources).to eq([portrait])
      expect(form.at_css('.portrait-credit').text).to include('Jane Photographer')
    end

    it 'offers a labelled way to clear the reviewed portrait, tied to the portrait shown' do
      get edit_case_path(this_case)

      checkbox = form.at_css('input[type=checkbox][name="case[clear_reviewed_portrait]"]')
      expect(checkbox).not_to be_nil
      expect(label_text_for('case_clear_reviewed_portrait')).to include('Clear this reviewed photo')
      expect(form.at_css('input[type=hidden][name="case[reviewed_portrait_seen]"]')['value'])
        .to eq(portrait)
    end

    it 'labels the separate box that deletes an upload kept under the reviewed portrait' do
      upload = Rack::Test::UploadedFile.new(
      Rails.root.join('app/assets/images/editcase.png'), 'image/png'
    )
      this_case.update!(avatar: upload)
      this_case.update_columns(default_avatar_url: portrait)

      get edit_case_path(this_case)

      expect(form_portrait_sources).to eq([portrait])
      expect(form.at_css('input[type=checkbox][name="case[remove_avatar]"]')).not_to be_nil
      expect(label_text_for('case_remove_avatar')).to include('uploaded image')
      expect(label_text_for('case_remove_avatar')).not_to include('Clear this reviewed photo')
    end

    it 'offers no clear option when the case has no reviewed portrait' do
      plain = create(:case)

      get edit_case_path(plain)

      expect(response.body).not_to include('name="case[clear_reviewed_portrait]"')
      expect(form_portrait_sources).to be_empty
    end
  end

  describe 'PATCH /cases/:slug with clear_reviewed_portrait' do
    def clear(value, seen: portrait)
      patch case_path(this_case), params: {
        case: { clear_reviewed_portrait: value, reviewed_portrait_seen: seen,
                summary: 'Cleared the reviewed photo' }
      }
      Case.find(this_case.id)
    end

    it 'removes the reviewed portrait and its credit, and records the edit in history',
       :versioning do
      cleared = clear('1')

      expect(response).to be_redirect
      expect(cleared.default_avatar_url).not_to eq(portrait)
      expect(cleared.default_avatar_url).to include('default-user-icon')
      expect(cleared.portrait_attribution).to be_empty
      expect(cleared.versions.reorder(id: :desc).first.comment).to eq('Cleared the reviewed photo')
    end

    it 'shows the default icon on the case page and the edit form afterwards' do
      cleared = clear('1')

      get case_path(cleared)
      expect(response.body).not_to include(portrait)
      expect(response.body).to include('default-user-icon')

      get edit_case_path(cleared)
      expect(form_portrait_sources).to be_empty
    end

    it 'keeps a portrait chosen after the form was opened and asks the editor to reload' do
      newer = 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Jane_Doe_newer.jpg'
      this_case.update_columns(default_avatar_url: newer, portrait_creator: 'Someone Else')

      kept = clear('1', seen: portrait)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('The reviewed photo changed after this form was opened')
      expect(kept.default_avatar_url).to eq(newer)
      expect(kept.portrait_creator).to eq('Someone Else')
    end

    it 'keeps the reviewed portrait when the box is left unticked' do
      kept = clear('0')

      expect(kept.default_avatar_url).to eq(portrait)
      expect(kept.portrait_creator).to eq('Jane Photographer')
    end
  end
end
