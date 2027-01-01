# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Case edit form portrait' do
  let(:user) { create(:user) }
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:this_case) do
    create(:case, default_avatar_url: portrait,
                  portrait_creator: 'Jane Photographer',
                  portrait_source_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg',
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

  def portrait_token_for(record)
    record.reviewed_portrait_token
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
        .to eq(portrait_token_for(this_case))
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

    it 'associates a visible label with the upload-only removal checkbox' do
      upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      uploaded_only = create(:case, avatar: upload)

      get edit_case_path(uploaded_only)

      checkbox = form.at_css('input[type=checkbox][name="case[remove_avatar]"]')
      expect(checkbox).not_to be_nil
      expect(label_text_for('case_remove_avatar')).to eq('Remove current image')
    end

    it 'offers no clear option when the case has no reviewed portrait' do
      plain = create(:case)

      get edit_case_path(plain)

      expect(response.body).not_to include('name="case[clear_reviewed_portrait]"')
      expect(form_portrait_sources).to be_empty
    end
  end

  describe 'PATCH /cases/:slug with clear_reviewed_portrait' do
    def clear(value, seen: portrait_token_for(this_case), extra: {})
      patch case_path(this_case), params: {
        case: { clear_reviewed_portrait: value, reviewed_portrait_seen: seen,
                summary: 'Cleared the reviewed photo' }.merge(extra)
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

    it 'keeps a portrait chosen after the form was opened and prevents an unchecked retry from clearing it' do
      initial_token = portrait_token_for(this_case)
      newer = 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Jane_Doe_newer.jpg'
      this_case.update_columns(default_avatar_url: newer, portrait_creator: 'Someone Else')

      kept = clear('1', seen: initial_token)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('The reviewed photo changed after this form was opened')
      expect(kept.default_avatar_url).to eq(newer)
      expect(kept.portrait_creator).to eq('Someone Else')

      # On re-render, the clear checkbox is reset to unchecked so resubmitting keeps the replacement.
      checkbox = form.at_css('input[type=checkbox][name="case[clear_reviewed_portrait]"]')
      expect(checkbox['checked']).to be_nil

      resubmitted_seen = form.at_css('input[type=hidden][name="case[reviewed_portrait_seen]"]')['value']
      retried = clear('0', seen: resubmitted_seen)
      expect(response).to be_redirect
      expect(retried.default_avatar_url).to eq(newer)
      expect(retried.portrait_creator).to eq('Someone Else')
    end

    it 'preserves the original seen token across a validation failure so a concurrent replacement is not cleared on retry' do
      initial_token = portrait_token_for(this_case)
      newer = 'https://upload.wikimedia.org/wikipedia/commons/2/2b/Jane_Doe_newer.jpg'
      this_case.update_columns(default_avatar_url: newer, portrait_creator: 'Someone Else')

      # First submit fails validation on blank summary while clear_reviewed_portrait is checked.
      clear('1', seen: initial_token, extra: { summary: '' })
      expect(response).to have_http_status(:ok)

      hidden_seen = form.at_css('input[type=hidden][name="case[reviewed_portrait_seen]"]')['value']
      expect(hidden_seen).to eq(initial_token)

      # Retrying with a summary still triggers the stale-clear guard and preserves the replacement.
      kept = clear('1', seen: hidden_seen, extra: { summary: 'Retrying edit' })
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('The reviewed photo changed after this form was opened')
      expect(kept.default_avatar_url).to eq(newer)
    end

    it 'keeps the reviewed portrait when removing only the underlying upload' do
      upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      this_case.update!(avatar: upload)
      this_case.update_columns(default_avatar_url: portrait, portrait_creator: 'Jane Photographer')

      get edit_case_path(this_case)
      avatar_seen = form.at_css('input[type=hidden][name="case[avatar_seen]"]')['value']
      updated = clear('0', extra: { remove_avatar: '1', avatar_seen:, summary: 'Removed old upload' })

      expect(response).to be_redirect
      expect(updated.avatar?).to be(false)
      expect(updated.default_avatar_url).to eq(portrait)
      expect(updated.portrait_creator).to eq('Jane Photographer')
    end

    it 'keeps the reviewed portrait when the box is left unticked' do
      kept = clear('0')

      expect(kept.default_avatar_url).to eq(portrait)
      expect(kept.portrait_creator).to eq('Jane Photographer')
    end

    it 'keeps a blank reviewed_portrait_seen blank across a validation failure so retry still refuses to clear' do
      clear('1', seen: '', extra: { summary: '' })
      expect(response).to have_http_status(:ok)

      hidden_seen = form.at_css('input[type=hidden][name="case[reviewed_portrait_seen]"]')['value']
      expect(hidden_seen).to eq('')

      kept = clear('1', seen: hidden_seen, extra: { summary: 'Retrying after validation error' })
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('The reviewed photo changed after this form was opened')
      expect(kept.default_avatar_url).to eq(portrait)
    end

    it 'keeps a newer uploaded image when an older edit form tries to remove the upload' do
      first_upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      replacement_upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/help_icon.png'), 'image/png'
      )
      this_case.update!(avatar: first_upload)
      this_case.update_columns(default_avatar_url: portrait, portrait_creator: 'Jane Photographer')

      get edit_case_path(this_case)
      initial_avatar_seen = form.at_css('input[type=hidden][name="case[avatar_seen]"]')&.[]('value')
      expect(initial_avatar_seen).to be_present

      this_case.update!(avatar: replacement_upload)
      this_case.update_columns(default_avatar_url: portrait, portrait_creator: 'Jane Photographer')

      kept = clear('0', extra: { remove_avatar: '1', avatar_seen: initial_avatar_seen, summary: 'Stale remove' })
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This case changed after the form was opened')
      expect(kept.avatar?).to be(true)
      expect(kept.avatar_identifier).to eq('help_icon.png')

      checkbox = form.at_css('input[type=checkbox][name="case[remove_avatar]"]')
      expect(checkbox['checked']).to be_nil
    end

    it 'keeps a newer uploaded image on an upload-only case when an older edit form tries to remove it' do
      first_upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      replacement_upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/help_icon.png'), 'image/png'
      )
      upload_case = create(:case, avatar: first_upload)

      get edit_case_path(upload_case)
      initial_avatar_seen = form.at_css('input[type=hidden][name="case[avatar_seen]"]')['value']

      upload_case.update!(avatar: replacement_upload)

      patch case_path(upload_case), params: {
        case: { remove_avatar: '1', avatar_seen: initial_avatar_seen, summary: 'Stale upload remove' }
      }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This case changed after the form was opened')
      expect(upload_case.reload.avatar?).to be(true)
      expect(upload_case.avatar_identifier).to eq('help_icon.png')
      expect(form.at_css('input[type=checkbox][name="case[remove_avatar]"]')['checked']).to be_nil
    end

    it 'keeps a blank avatar_seen blank across a validation failure so retry still refuses to remove the upload' do
      upload = Rack::Test::UploadedFile.new(
        Rails.root.join('app/assets/images/editcase.png'), 'image/png'
      )
      upload_case = create(:case, avatar: upload)

      patch case_path(upload_case), params: {
        case: { remove_avatar: '1', avatar_seen: '', summary: '' }
      }
      expect(response).to have_http_status(:ok)

      hidden_seen = form.at_css('input[type=hidden][name="case[avatar_seen]"]')['value']
      expect(hidden_seen).to eq('')

      patch case_path(upload_case), params: {
        case: { remove_avatar: '1', avatar_seen: hidden_seen, summary: 'Retrying after validation error' }
      }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This case changed after the form was opened')
      expect(upload_case.reload.avatar?).to be(true)
    end
  end

  describe 'PATCH /cases/:slug with remove_avatar from an older edit form' do
    def upload(name)
      Rack::Test::UploadedFile.new(Rails.root.join('app/assets/images', name), 'image/png')
    end

    def seen_token
      get edit_case_path(upload_case)
      form.at_css('input[type=hidden][name="case[avatar_seen]"]')['value']
    end

    def submit(values)
      patch case_path(upload_case), params: { case: { summary: 'Edited the upload' }.merge(values) }
    end

    let!(:upload_case) { create(:case, avatar: upload('editcase.png')) }
    let!(:old_token) { seen_token }

    def replace_upload
      Case.find(upload_case.id).update!(avatar: upload('help_icon.png'))
    end

    def expect_newer_upload_kept
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('This case changed after the form was opened')
      expect(Case.find(upload_case.id).avatar_identifier).to eq('help_icon.png')
    end

    it 'keeps the newer upload when a new file is picked together with the remove box' do
      replace_upload

      submit(avatar: upload('editcase.png'), remove_avatar: '1', avatar_seen: old_token)

      expect_newer_upload_kept
    end

    %w[off FALSE].each do |value|
      it "keeps the newer upload when the remove value is #{value.inspect}" do
        replace_upload

        submit(remove_avatar: value, avatar_seen: old_token)

        expect_newer_upload_kept
      end

      it "keeps the old token across a failed save and resubmit with #{value.inspect}" do
        replace_upload

        submit(remove_avatar: value, avatar_seen: old_token, summary: '')

        expect(response).to have_http_status(:ok)
        resubmitted = form.at_css('input[type=hidden][name="case[avatar_seen]"]')['value']
        expect(resubmitted).to eq(old_token)

        submit(remove_avatar: value, avatar_seen: resubmitted)

        expect_newer_upload_kept
      end
    end

    it 'removes the upload when a current form picks a new file and ticks remove' do
      submit(avatar: upload('help_icon.png'), remove_avatar: '1', avatar_seen: old_token)

      expect(response).to be_redirect
      expect(Case.find(upload_case.id).avatar?).to be(false)
    end

    it 'keeps the reviewed portrait when a current form picks a new file and ticks remove' do
      upload_case.update_columns(default_avatar_url: portrait, portrait_creator: 'Jane Photographer')
      token = seen_token

      submit(avatar: upload('help_icon.png'), remove_avatar: '1', avatar_seen: token)

      expect(response).to be_redirect
      saved = Case.find(upload_case.id)
      expect(saved.avatar?).to be(false)
      expect(saved.default_avatar_url).to eq(portrait)
      expect(saved.portrait_creator).to eq('Jane Photographer')
    end
  end

  describe 'PATCH /cases/:slug after an ordinary edit note that reads like a photo choice', :versioning do
    it 'still clears the reviewed portrait shown on the older form' do
      get edit_case_path(this_case)
      seen = form.at_css('input[type=hidden][name="case[reviewed_portrait_seen]"]')['value']

      patch case_path(this_case), params: {
        case: { overview: 'Updated notes', summary: 'Applied reviewed profile picture notes to the overview' }
      }
      expect(response).to be_redirect
      expect(Case.find(this_case.id).overview).to include('Updated notes')

      patch case_path(this_case.reload), params: {
        case: { clear_reviewed_portrait: '1', reviewed_portrait_seen: seen, summary: 'Cleared the photo' }
      }

      expect(response).to be_redirect
      expect(Case.find(this_case.id).default_avatar_url).not_to eq(portrait)
    end
  end
end
