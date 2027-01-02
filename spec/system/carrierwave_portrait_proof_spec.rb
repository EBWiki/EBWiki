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
  # Made-up, non-square picture: the side stripes must be cropped off the case page.
  let(:fixture) do
    path = Rails.root.join('tmp/portrait_proof.png')
    FileUtils.mkdir_p(path.dirname)
    picture = (Vips::Image.black(900, 600) + [90, 169, 208]).cast(:uchar)
    picture = picture.copy(interpretation: :srgb)
    picture = picture.draw_rect([200, 40, 40], 0, 0, 150, 600, fill: true)
    picture = picture.draw_rect([230, 200, 40], 750, 0, 150, 600, fill: true)
    picture = picture.draw_circle([224, 172, 135], 450, 230, 130, fill: true)
    picture = picture.draw_circle([38, 90, 58], 450, 640, 240, fill: true)
    picture.write_to_file(path.to_s)
    path
  end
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
    MadeUpPortraitStore.remove!(this_case) if defined?(saved) && saved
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
    expect(page).to have_field('photoCover_article', with: 'portrait_proof.png', wait: 5)
    page.execute_script(
      "document.getElementById('photoCover_article').scrollIntoView({ block: 'center' })"
    )

    FileUtils.mkdir_p(proof_dir)
    page.save_screenshot(proof_dir.join('carrierwave-upload-form.png').to_s) # rubocop:disable Lint/Debugger

    fill_in 'Summary', with: 'CarrierWave proof: attach case portrait via the edit form.'
    click_button 'Update Case'

    expect(page).to have_css('.ebwiki-case__portrait-photo', wait: 10)
    page.execute_script(
      "document.querySelector('.ebwiki-case__portrait-photo')?.scrollIntoView({ block: 'center' })"
    )
    page.save_screenshot(proof_dir.join('carrierwave-case-with-photo.png').to_s) # rubocop:disable Lint/Debugger
  end
end
