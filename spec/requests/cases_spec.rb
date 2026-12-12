# frozen_string_literal: true

require 'rails_helper'
# rubocop:disable Metrics/BlockLength
RSpec.describe 'Cases', type: :request do
  describe 'GET /cases' do
    context 'will get list of cases' do
      before { get '/cases', params: {}, headers: {} }

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return the list of cases' do
        expect(response.body).to include('cases')
      end
    end
  end

  describe 'GET /cases/:slug' do
    let(:_case) { create(:case) }

    context 'will get case page' do
      before { get "/cases/#{_case.slug}", params: {}, headers: {} }

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return the case page' do
        expect(response.body).to include(_case.title)
      end
    end

    context 'with editor markup in the main content fields' do
      let(:_case) do
        create(:case, overview: '<div>First</div><div>Second</div>',
                      litigation: '<ul><li>Lawsuit filed</li></ul>')
      end

      before { get "/cases/#{_case.slug}", params: {}, headers: {} }

      it 'renders each field inside a styled rich-text block, not a paragraph' do
        page = Nokogiri::HTML(response.body)

        expect(page.css('.case-rich-text > div').map(&:text)).to include('First', 'Second')
        expect(page.css('.case-rich-text ul li').map(&:text)).to eq ['Lawsuit filed']
      end
    end
  end

  describe 'GET /cases/new' do
    let(:user) { create(:user) }
    let(:redis) { MockRedis.new }

    before do
      sign_in user
      get '/cases/new', params: {}, headers: {}
    end

    it 'will return status code 200' do
      expect(response).to have_http_status(200)
    end

    it 'will return the agency form' do
      expect(response.body).to include('New Case')
    end

    it 'renders a Trix editor for each main content field instead of CKEditor' do
      %w[case_overview case_litigation case_community_action].each do |input_id|
        expect(response.body).to include(%(<trix-editor input="#{input_id}"))
      end
      expect(response.body).not_to include('ckeditor')
    end
  end

  describe 'GET /cases/:slug/edit' do
    let(:user) { create(:user) }
    let(:_case) { create(:case) }

    before do
      sign_in user
      get "/cases/#{_case.slug}/edit", params: {}, headers: {}
    end

    it 'will return status code 200' do
      expect(response).to have_http_status(200)
    end

    it 'will return the case form' do
      expect(response.body).to include 'Summary'
    end

    it 'loads the stored overview into the editor input' do
      input = Nokogiri::HTML(response.body).at_css('input[type=hidden]#case_overview')
      expect(input['value']).to eq _case.overview
    end
  end

  describe 'POST /cases' do
    let(:user) { create(:user) }
    let(:params) { { case: attributes_for(:case) } }
    let(:bad_params) { { case: { city: 'Beaumont' } } }
    let(:html_blurb) { '<script>alert(1)</script>Hello <b>world</b>' }
    let(:params_with_html_blurb) do
      { case: attributes_for(:case).merge(blurb: html_blurb, state_id: create(:state).id) }
    end

    context 'when the case is successfully saved' do
      before do
        sign_in user
        post '/cases', params: params, headers: {}
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will navigate to the case show page' do
        expect(response.body).to include(params[:case][:title])
      end
    end

    context 'when the case has errors' do
      before do
        sign_in user
        post '/cases', params: bad_params, headers: {}
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will navigate to the case form' do
        expect(response.body).to include('New Case')
      end
    end

    context 'when the blurb contains HTML' do
      before do
        sign_in user
        post '/cases', params: params_with_html_blurb, headers: {}
      end

      it 'stores the blurb without HTML tags' do
        saved_case = Case.find_by!(title: params_with_html_blurb[:case][:title])
        expect(saved_case.blurb).to eq('alert(1)Hello world')
        expect(saved_case.blurb).not_to match(/<[^>]+>/)
      end
    end
  end

  describe 'PATCH /cases/:slug' do
    let(:user) { create(:user) }
    let(:_case) { create(:case) }
    let(:params) { { case: { city: 'Albany' } } }
    let(:bad_params) { { case: { date: Date.tomorrow } } }

    context 'when the case is successfully updated' do
      before do
        sign_in user
        patch "/cases/#{_case.slug}", params: params, headers: {}
      end

      it 'will redirect to the case show page' do
        expect(response).to be_redirect
      end
    end

    context 'when the case has errors' do
      before do
        sign_in user
        patch "/cases/#{_case.slug}", params: bad_params, headers: {}
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will navigate to the case form' do
        expect(response.body).to include('Editing')
      end
    end

    context 'when the blurb contains HTML' do
      let(:html_blurb) { '<script>alert(1)</script>Hello <b>world</b>' }
      let(:params) { { case: { blurb: html_blurb, summary: 'Stripped HTML from blurb' } } }

      before do
        sign_in user
        patch "/cases/#{_case.slug}", params: params, headers: {}
      end

      it 'stores the blurb without HTML tags' do
        expect(_case.reload.blurb).to eq('alert(1)Hello world')
        expect(_case.reload.blurb).not_to match(/<[^>]+>/)
      end
    end
  end

  describe 'GET /cases/:slug/followers' do
    let(:users) { create_list(:user, 5) }
    let(:_case) { create(:case) }

    context 'will get followers page' do
      before do
        users.map { |user| user.follow(_case) }
        get "/cases/#{_case.slug}/followers"
      end

      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return a list of followers' do
        expect(response.body).to include('followers')
      end
    end
  end

  describe 'GET /cases/:slug/history' do
    let(:_case) { create(:case) }

    before { get "/cases/#{_case.slug}/history", params: {}, headers: {} }

    context 'will get history page' do
      it 'will return status code 200' do
        expect(response).to have_http_status(200)
      end

      it 'will return the history of the case' do
        expect(response.body).to include('history')
      end
    end
  end
end
# rubocop:enable Metrics/BlockLength
