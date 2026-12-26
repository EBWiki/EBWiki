# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Case edit form portrait controls', type: :system do
  include Devise::Test::IntegrationHelpers

  def save_evidence(name)
    FileUtils.mkdir_p(Rails.root.join('tmp/screenshots'))
    page.save_screenshot(Rails.root.join("tmp/screenshots/#{name}.png").to_s)
  end

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the case edit portrait system specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
  end

  let(:user) { create(:user) }
  let(:portrait) { 'https://upload.wikimedia.org/wikipedia/commons/1/1a/Jane_Doe_portrait.jpg' }
  let(:upload) do
    Rack::Test::UploadedFile.new(
      Rails.root.join('app/assets/images/editcase.png'), 'image/png'
    )
  end

  it 'shows the reviewed portrait, credit, and labelled clear/upload controls across viewports' do
    this_case = create(:case, avatar: upload)
    this_case.update_columns(
      default_avatar_url: portrait,
      portrait_creator: 'Jane Photographer',
      portrait_source_url: 'https://commons.wikimedia.org/wiki/File:Jane_Doe_portrait.jpg',
      portrait_license: 'CC BY 4.0',
      portrait_license_url: 'https://creativecommons.org/licenses/by/4.0/'
    )

    sign_in user

    {
      '390x844' => [390, 844],
      '768x1024' => [768, 1024],
      '1440x900' => [1440, 900]
    }.each do |label, (width, height)|
      page.current_window.resize_to(width, height)
      visit edit_case_path(this_case)

      expect(page).to have_css("img.case-form-portrait[src='#{portrait}']")
      expect(page).to have_css('.portrait-credit', text: 'Jane Photographer')
      expect(page).to have_unchecked_field(
        'Clear this reviewed photo (the case page goes back to the uploaded image or the default icon)'
      )
      expect(page).to have_unchecked_field(
        'Also delete the uploaded image kept underneath the reviewed photo'
      )

      save_evidence("case-edit-portrait-#{label}")
    end
  end

  it 'associates the upload-only removal checkbox with its visible label' do
    upload_only = create(:case, avatar: upload)
    sign_in user

    page.current_window.resize_to(1440, 900)
    visit edit_case_path(upload_only)

    expect(page).to have_css('img.case-form-portrait')
    expect(page).to have_unchecked_field('Remove current image')
    expect(page).not_to have_field('Clear this reviewed photo')
  end
end
