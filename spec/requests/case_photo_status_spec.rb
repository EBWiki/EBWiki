# frozen_string_literal: true

require 'rails_helper'

# A hidden or removed photo must not show on the case page or its search card.
RSpec.describe 'Case photo status', type: :request do
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:reviewed_case) do
    create(:case, title: 'Sample reviewed case', default_avatar_url: portrait,
                  portrait_creator: 'Jane Photographer')
  end
  let(:upload_case) do
    create(:case, title: 'Sample upload case',
                  avatar: Rack::Test::UploadedFile.new(
                    Rails.root.join('spec/fixtures/files/portrait.png'), 'image/png'
                  ))
  end

  def pages_for(this_case)
    [case_path(this_case), search_path(query: this_case.title)].map do |path|
      get path
      expect(response).to have_http_status(:ok)
      response.body
    end
  end

  [nil, 'shown'].each do |status|
    it "shows the photo and credit when the photo status is #{status.inspect}" do
      reviewed_case.update!(photo_status: status)
      upload_case.update!(photo_status: status)

      case_page, search_page = pages_for(reviewed_case)
      expect(case_page).to include(portrait, 'Jane Photographer')
      expect(search_page).to include(portrait)
      expect(pages_for(upload_case)).to all(include('large_avatar_portrait.png'))
    end
  end

  %w[hidden removed].each do |status|
    it "shows the placeholder and no photo or credit when the photo is #{status}" do
      reviewed_case.update!(photo_status: status)
      upload_case.update!(photo_status: status)

      pages = pages_for(reviewed_case) + pages_for(upload_case)

      expect(pages).to all(include('default-user-icon'))
      pages.each do |page|
        expect(page).not_to include(portrait, 'Jane Photographer', 'large_avatar_portrait.png')
      end
    end
  end
end
