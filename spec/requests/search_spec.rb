# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Search results', type: :request do
  describe 'GET /search' do
    let(:texas) { FactoryBot.create(:state_texas) }
    let!(:case_without_subject) do
      FactoryBot.create(
        :case,
        title: 'Sven Svensson',
        city: 'Houston',
        state: texas,
        date: 1.week.ago,
        summary: 'initial entry'
      )
    end

    it 'renders a matching case that has no avatar and no subjects' do
      expect(case_without_subject.subjects).to be_empty
      expect(case_without_subject.avatar?).to be(false)

      get search_path, params: { query: 'Sven' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Sven Svensson')
    end
  end
end
