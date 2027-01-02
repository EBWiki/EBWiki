# frozen_string_literal: true

require 'rails_helper'

# Saves case and edit screenshots for pull request evidence. Runs only when CAPTURE_EVIDENCE=1.
RSpec.describe 'Visitor dates visual evidence', type: :system do
  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
  end

  before do
    unless ENV['CAPTURE_EVIDENCE'] == '1'
      skip 'Set CAPTURE_EVIDENCE=1 to write screenshots under brand/ebwiki/evidence/pull-4741'
    end
    skip 'Chrome is required' unless ChromeLocator.new.available?

    driven_by CaseMapChromeDriver::NAME
    stub_const('MapsHelper::CASE_MAP_TILE_URL', CaseMapTileStub::URL_TEMPLATE)
  end

  let(:state) { create(:state_ny) }
  let(:this_case) do
    record = create(:case, city: 'Albany', state: state, date: Date.new(2026, 4, 3),
                           latitude: 42.6526, longitude: -73.7562)
    record.subjects.create!(name: 'Sample Person', age: 30,
                            gender: create(:gender), ethnicity: create(:ethnicity))
    record
  end

  let(:output_dir) { Rails.root.join('brand/ebwiki/evidence/pull-4741') }

  def set_language(tag)
    page.driver.browser.execute_cdp('Network.enable')
    page.driver.browser.execute_cdp('Network.setExtraHTTPHeaders',
                                    headers: { 'Accept-Language' => tag })
  end

  def set_viewport(width:, height:, mobile:)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                    width: width, height: height, mobile: mobile, deviceScaleFactor: 1)
  end

  def save_shot(name)
    FileUtils.mkdir_p(output_dir)
    page.save_screenshot(output_dir.join("#{name}.png").to_s)
  end

  %w[en-US en-GB].each do |tag|
    label = tag.downcase

    it "captures the case page and edit form for #{tag}" do
      set_language(tag)

      set_viewport(width: 360, height: 780, mobile: true)
      visit case_path(this_case)
      expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)
      save_shot("case-#{label}-360")

      set_viewport(width: 1280, height: 900, mobile: false)
      visit case_path(this_case)
      expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)
      save_shot("case-#{label}-desktop")

      visit edit_case_path(this_case)
      save_shot("case-edit-#{label}-desktop")
    end
  end

  after do
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    nil
  end
end
