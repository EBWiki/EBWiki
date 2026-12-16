# frozen_string_literal: true

require 'rails_helper'

# The globe must show who made it and whose imagery it draws: the attribution
# line under the globe, and Cesium's credit area (Cesium's logo plus the Esri and
# OpenStreetMap credits). frontend/globe/mapStack.test.mjs only reads the source
# code. This spec loads the page in Chrome and checks what is actually painted.
RSpec.describe 'Globe attribution', type: :system do
  credit_area = '.cesium-widget-credits'
  credit_selectors = [
    '.globe-attribution',
    credit_area,
    '.cesium-credit-logoContainer',
    '.cesium-credit-textContainer'
  ]
  desktop = { width: 1280, height: 900, mobile: false }
  screens = { 'desktop' => desktop, 'phone' => { width: 390, height: 844, mobile: true } }

  def use_screen(screen)
    page.driver.browser.execute_cdp(
      'Emulation.setDeviceMetricsOverride',
      width: screen[:width], height: screen[:height], deviceScaleFactor: 1, mobile: screen[:mobile]
    )
  end

  def load_globe_with_credits
    visit globe_maps_path
    expect(page).to have_css('#globe-viewport[data-case-count]', wait: 20)
    expect(page).to have_css('.cesium-widget-credits', text: 'OpenStreetMap', wait: 20)
  end

  def hide_with_css(rule)
    page.execute_script(<<~JS, rule)
      const style = document.createElement('style');
      style.id = 'spec-hide-credits';
      style.textContent = arguments[0];
      document.head.appendChild(style);
    JS
  end

  def remove_hiding_css
    page.execute_script("document.getElementById('spec-hide-credits')?.remove()")
  end

  before do
    create(:case, title: 'Globe Attribution Case', city: 'Albany')
  end

  screens.each do |name, screen|
    it "paints the attribution line and Cesium's credits on #{name} " \
       "(#{screen[:width]}x#{screen[:height]})" do
      use_screen(screen)
      load_globe_with_credits

      # Confirms the screen size took effect. The phone layout is 393px wide on a 390px
      # screen (a separate 3px overflow), so the browser zooms out slightly.
      expect(page.evaluate_script('window.innerWidth')).to be_within(10).of(screen[:width])
      credit_text = page.find(credit_area).text
      expect(credit_text).to include('Esri')
      expect(credit_text).to include('OpenStreetMap')
      credit_selectors.each { |selector| expect(selector).to be_painted_on_screen }
    end
  end

  # Proves the check above can fail: CSS alone, with no JavaScript change, hides
  # the credit area, and the check must report it.
  it 'reports the credit area as hidden when CSS alone hides it' do
    use_screen(desktop)
    load_globe_with_credits
    expect(credit_area).to be_painted_on_screen

    [
      "#{credit_area} { display: none !important; }",
      "#{credit_area} { visibility: hidden !important; }",
      "#{credit_area} { opacity: 0 !important; }",
      "#{credit_area} { position: fixed !important; left: -10000px !important; }"
    ].each do |rule|
      hide_with_css(rule)
      expect(credit_area).not_to be_painted_on_screen, "#{rule} was not detected"
      remove_hiding_css
    end

    expect(credit_area).to be_painted_on_screen
  end

  it 'reports the attribution line as covered when another element is drawn over it' do
    use_screen(desktop)
    load_globe_with_credits

    hide_with_css(<<~CSS)
      body::after {
        content: ''; position: fixed; inset: 0; background: #fff; z-index: 2147483647;
      }
    CSS

    report = OnScreenVisibility.report(page, '.globe-attribution')
    expect(report.visible).to be(false)
    expect(report.reason).to start_with('covered by')
  end
end
