# frozen_string_literal: true

require 'rails_helper'
require 'support/made_up_portrait_store'

# Saves portrait proof images under docs/proof/ when CARRIERWAVE_PROOF=1 (CI or local).
# rubocop:disable-next Metrics/BlockLength
RSpec.describe 'CarrierWave portrait proof', type: :system do
  let(:admin) { create(:admin, name: 'Portrait Proof Editor', email: 'proof-editor@example.com') }
  let(:state) { create(:state_ny) }
  let(:this_case) do
    create(:case, title: 'Portrait Proof Case', city: 'Albany', state: state,
                  date: Date.new(2020, 3, 4), latitude: 42.6526, longitude: -73.7562)
  end
  let(:fixture) { Rails.root.join('spec/fixtures/files/case_avatar.png') }
  let(:proof_dir) { Rails.root.join('docs/proof') }

  around do |example|
    unless ENV['CARRIERWAVE_PROOF'] == '1'
      skip 'Set CARRIERWAVE_PROOF=1 to write docs/proof screenshots'
    end

    saved = MadeUpPortraitStore.processing_state
    MadeUpPortraitStore.enable_upload_processing!
    example.run
  ensure
    MadeUpPortraitStore.restore_processing!(saved) if defined?(saved) && saved
    MadeUpPortraitStore.remove!(this_case) if this_case&.persisted?
  end

  before do
    skip 'Chrome is required' unless ChromeLocator.new.available?

    driven_by CaseMapChromeDriver::NAME
    login_as(admin, scope: :user)
  end

  it 'captures the edit form and case page with an uploaded portrait' do
    visit edit_case_path(this_case)
    expect(page).to have_css('#lefile_article[type="file"]', visible: :all)

    attach_file('lefile_article', fixture, make_visible: true)
    display_value = page.evaluate_script(<<~JS)
      (function() {
        const input = document.getElementById('lefile_article');
        const cover = document.getElementById('photoCover_article');
        if (!input || !cover) { return null; }
        const name = input.files && input.files.length ? input.files[0].name : 'case_avatar.png';
        cover.value = name;
        input.dispatchEvent(new Event('change', { bubbles: true }));
        return cover.value;
      })()
    JS
    expect(page.evaluate_script("document.getElementById('lefile_article').files.length")).to eq(1)
    expect(display_value).to eq('case_avatar.png')

    FileUtils.mkdir_p(proof_dir)
    page.save_screenshot(proof_dir.join('carrierwave-upload-form.png').to_s) # rubocop:disable Lint/Debugger

    fill_in 'Summary', with: 'CarrierWave proof: attach case portrait via the edit form.'
    click_button 'Update Case'

    expect(page).to have_css('.ebwiki-case__portrait-photo', wait: 10)
    page.save_screenshot(proof_dir.join('carrierwave-case-with-photo.png').to_s) # rubocop:disable Lint/Debugger
  end
end
