# frozen_string_literal: true

require 'rails_helper'

# Case page header order matches the Light Atlas case spec (portrait, share row, editors row).
RSpec.describe 'Case page header', type: :system do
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

  def set_viewport(width:, height:, mobile:)
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                    width: width, height: height, mobile: mobile, deviceScaleFactor: 1)
  end

  def header_order_script
    <<~JS
      (function () {
        const header = document.querySelector('.ebwiki-case__header');
        const heading = document.querySelector('.ebwiki-case__heading');
        const portrait = document.querySelector('.ebwiki-case__portrait');
        const share = document.querySelector('.ebwiki-case__share');
        const editors = document.querySelector('.ebwiki-case__editors');
        const name = document.querySelector('.ebwiki-case-name');
        const copyButton = document.querySelector('.ebwiki-case__copy-link');
        const tumblr = document.querySelector('.ssb-tumblr');
        const portraitBox = portrait.getBoundingClientRect();
        const nameBox = name.getBoundingClientRect();
        const shareBox = share.getBoundingClientRect();
        const editorsBox = editors.getBoundingClientRect();
        const headingBox = heading.getBoundingClientRect();
        return {
          headingBeforePortrait: heading.compareDocumentPosition(portrait) & Node.DOCUMENT_POSITION_FOLLOWING,
          shareBeforeEditors: share.compareDocumentPosition(editors) & Node.DOCUMENT_POSITION_FOLLOWING,
          portraitBelowHeading: portraitBox.top >= headingBox.bottom - 2,
          portraitRightOfName: portraitBox.left > nameBox.left + 40,
          copyButtonHeight: copyButton.getBoundingClientRect().height,
          hasTumblr: Boolean(tumblr),
          hasCopyLabel: copyButton && copyButton.textContent.trim() === 'Copy link',
          shareHasAriaLive: Boolean(share.querySelector('[aria-live]'))
        };
      })()
    JS
  end

  shared_examples 'case header matches the Atlas spec' do |width:, height:, mobile:, desktop:|
    before { set_viewport(width: width, height: height, mobile: mobile) }

    it 'orders portrait, share and editors correctly' do
      visit case_path(this_case)
      expect(page).to have_css('#case-location-map[data-case-map-state="ready"]', wait: 20)

      order = page.evaluate_script(header_order_script)
      expect(order['headingBeforePortrait']).to be_positive
      expect(order['shareBeforeEditors']).to be_positive
      expect(order['hasTumblr']).to be(false)
      expect(order['hasCopyLabel']).to be(true)
      expect(order['shareHasAriaLive']).to be(true)
      expect(order['copyButtonHeight']).to be >= 44

      expect(page).to have_css('.ebwiki-case__heading + .ebwiki-case__portrait')

      if desktop
        expect(order['portraitRightOfName']).to be(true)
      else
        expect(order['portraitBelowHeading']).to be(true)
      end
    end
  end

  include_examples 'case header matches the Atlas spec', width: 360, height: 780, mobile: true,
                                                         desktop: false
  include_examples 'case header matches the Atlas spec', width: 1280, height: 900, mobile: false,
                                                         desktop: true

  after do
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    nil
  end
end
