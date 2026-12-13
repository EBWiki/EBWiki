# frozen_string_literal: true

# Small test photos for the case photo uploads, one for each size and file
# type an editor might try (spec/fixtures/files/case_photos), and the steps an
# editor takes to upload one. Shared by the uploader spec and the Cucumber
# use cases in features/case_photos.
module CasePhotoFiles
  DIR = Rails.root.join('spec/fixtures/files/case_photos')

  def case_photo_path(name)
    DIR.join(name).to_s
  end

  def case_photo(name)
    Rack::Test::UploadedFile.new(case_photo_path(name))
  end

  # Opens the case's edit page, picks the photo and saves the case.
  def upload_on_edit(this_case, name)
    visit "/cases/#{this_case.id}/edit"
    attach_file 'lefile_article', case_photo_path(name)
    fill_in 'case_summary', with: 'Added a photo'
    click_button 'Update Case'
  end

  # The address of the case picture on the case page, or nil.
  def portrait_on_case_page(this_case)
    visit "/cases/#{this_case.reload.slug}"
    page.all('img').map { |img| img[:src] }.find { |src| src.to_s.include?('large_avatar') }
  end
end

if RSpec.respond_to?(:configure)
  RSpec.configure do |config|
    config.include CasePhotoFiles, type: :feature
    config.include CasePhotoFiles, type: :uploader
  end
end
