# frozen_string_literal: true

require 'rails_helper'

# Empty portrait frame height should follow the same viewport breakpoint as the header grid.
RSpec.describe 'No-photo portrait breakpoint', type: :system do
  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
  end

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    stub_const('MapsHelper::CASE_MAP_TILE_URL', CaseMapTileStub::URL_TEMPLATE)
  end

  let(:state) { create(:state_ny) }
  let(:this_case) do
    record = create(:case, city: 'Albany', state: state, date: Date.new(2020, 3, 4),
                           latitude: 42.6526, longitude: -73.7562)
    record.subjects.create!(name: 'Sample Person', age: 30,
                            gender: create(:gender), ethnicity: create(:ethnicity))
    record
  end

  let(:evidence_dir) { Rails.root.join('brand/ebwiki/evidence/no-photo-header-breakpoint') }

  def set_viewport(width:, height:)
    page.current_window.resize_to(width, height)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                    width: width, height: height, mobile: false, deviceScaleFactor: 1)
  end

  def save_evidence(name)
    return unless ENV['CAPTURE_BREAKPOINT']

    FileUtils.mkdir_p(evidence_dir)
    page.save_screenshot(evidence_dir.join("#{name}.png").to_s)
  end

  def no_photo_height
    page.evaluate_script(<<~JS)
      (function () {
        const box = document.querySelector('.ebwiki-case__no-photo');
        return box ? box.getBoundingClientRect().height : null;
      })()
    JS
  end

  it 'uses the tall desktop frame when the header is in two columns around 800px' do
    set_viewport(width: 800, height: 900)
    visit case_path(this_case)
    expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)

    save_evidence(ENV['CAPTURE_BREAKPOINT']) if ENV['CAPTURE_BREAKPOINT']

    expect(no_photo_height).to be_within(12).of(300)
  end

  after do
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    nil
  end
end
