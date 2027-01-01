# frozen_string_literal: true

require 'rails_helper'

# Editors can give a picture in case text a fixed size. It must stay inside a phone screen.
RSpec.describe 'Case text on a phone', type: :system do
  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the page evidence specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
    page.driver.browser.execute_cdp('Emulation.setDeviceMetricsOverride',
                                    width: 360, height: 780, mobile: true, deviceScaleFactor: 1)
  end

  after do
    page.driver.browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  rescue StandardError
    nil
  end

  it 'shrinks a wide picture to the column' do
    picture = '<img src="/assets/default-user-icon.png" alt="" width="900" height="300" ' \
              'style="width: 900px; height: 300px">'
    this_case = create(:case, overview: "A made-up account. #{picture}")

    visit case_path(this_case)

    widths = page.evaluate_script(<<~JS)
      (function () {
        const text = document.querySelector('.ebwiki-case__text');
        return [text.querySelector('img').getBoundingClientRect().width, text.clientWidth];
      })()
    JS

    expect(widths.first).to be <= widths.last

    overflow = page.evaluate_script('document.documentElement.scrollWidth')
    expect(overflow).to be <= 360
  end
end
