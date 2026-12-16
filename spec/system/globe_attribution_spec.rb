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
  # The globe adds these two credits itself (frontend/globe/mapStack.js). Each one
  # is checked on its own, because the text container passes when any one child
  # is painted.
  imagery_credits = { 'esri' => 'Powered by Esri', 'osm' => '© OpenStreetMap contributors' }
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

  # Cesium gives a credit no class of its own, so this marks the innermost element
  # in the text container that holds each credit's text, and returns its selector.
  def imagery_credit_selector(key, text)
    tagged = page.evaluate_script(<<~JS, key, text)
      (function (key, text) {
        const container = document.querySelector('.cesium-credit-textContainer');
        if (!container) return false;
        const holders = Array.from(container.querySelectorAll('*'))
          .filter((node) => node.textContent.includes(text));
        const innermost = holders.find((node) => !holders.some((other) => other !== node && node.contains(other)));
        if (!innermost) return false;
        innermost.setAttribute('data-spec-credit', key);
        return true;
      })(arguments[0], arguments[1])
    JS
    raise "no element in the credit text holds #{text.inspect}" unless tagged

    "[data-spec-credit=\"#{key}\"]"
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
      imagery_credits.each do |key, text|
        expect(imagery_credit_selector(key, text)).to be_painted_on_screen
      end
    end
  end

  # Hiding one imagery credit must be reported for that credit alone, even though
  # the text container around both still passes.
  imagery_credits.each do |hidden_key, hidden_text|
    shown_key, shown_text = imagery_credits.find { |key, _| key != hidden_key }

    it "reports only the #{hidden_key} credit when CSS hides just that one" do
      use_screen(desktop)
      load_globe_with_credits
      hidden = imagery_credit_selector(hidden_key, hidden_text)
      shown = imagery_credit_selector(shown_key, shown_text)
      expect(hidden).to be_painted_on_screen

      hide_with_css("#{hidden} { display: none !important; }")

      expect(hidden).not_to be_painted_on_screen
      expect(shown).to be_painted_on_screen
      expect('.cesium-credit-textContainer').to be_painted_on_screen
    end
  end

  # Cesium's Viewer lays the credits out inline, so on a narrow screen one credit can
  # wrap onto two lines. The centre of its outer box then lands beside both lines,
  # where the browser reports div.cesium-viewer-bottom. The check must still pass.
  it 'reports a credit that wraps onto two lines as painted' do
    use_screen(desktop)
    load_globe_with_credits
    osm = imagery_credit_selector('osm', imagery_credits['osm'])

    wrapped = page.evaluate_script(<<~JS, osm)
      (function (selector) {
        const credit = document.querySelector(selector);
        const bottom = document.querySelector('.cesium-viewer-bottom');
        for (let width = 400; width >= 60; width -= 5) {
          bottom.style.width = width + 'px';
          if (credit.getClientRects().length > 1) return true;
        }
        return false;
      })(arguments[0])
    JS

    expect(wrapped).to be(true), 'no width of .cesium-viewer-bottom made the OpenStreetMap credit wrap'
    expect(osm).to be_painted_on_screen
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
      "#{credit_area} { position: fixed !important; left: -10000px !important; }",
      '.cesium-viewer-bottom { height: 1px !important; overflow: hidden !important; }'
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
