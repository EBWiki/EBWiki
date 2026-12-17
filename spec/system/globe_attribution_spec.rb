# frozen_string_literal: true

require 'rails_helper'

# The globe must show who made it and whose imagery it draws: the attribution
# line under the globe, and Cesium's credit area (Cesium's logo plus the Esri and
# OpenStreetMap credits). frontend/globe/mapStack.test.mjs only reads the source
# code. This spec loads the page in Chrome and checks what is actually painted.
RSpec.describe 'Globe attribution', type: :system do
  credit_area = '.cesium-widget-credits'
  author_link = '.globe-attribution a'
  logo_image = '.cesium-credit-logoContainer img'
  # The author link and the logo image are checked on their own as well: a
  # container passes when display: none takes one child out, or when a sized link
  # holds no image.
  credit_selectors = [
    '.globe-attribution',
    author_link,
    credit_area,
    '.cesium-credit-logoContainer',
    logo_image,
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

  # The globe waits on two outside services before it is ready: keyless terrain and
  # Esri's imagery service (frontend/globe/terrain.js and imagery.js). A slow answer
  # from either would fail an example before it looks at a credit, so the browser
  # refuses them at once. The globe then takes its own fallbacks (an ellipsoid and
  # OpenStreetMap imagery) and still adds both static credits in mapStack.js, so the
  # credits checked here are Cesium's real ones.
  def refuse_outside_globe_services
    browser = page.driver.browser
    browser.execute_cdp('Network.enable')
    browser.execute_cdp('Network.setBlockedURLs',
                        urls: ['*terrain.reearth.land*', '*services.arcgisonline.com*'])
  end

  def load_globe_with_credits
    refuse_outside_globe_services
    visit globe_maps_path
    expect(page).to have_css('#globe-viewport[data-case-count]', wait: 20)
    expect(page).to have_css('.cesium-widget-credits', text: 'OpenStreetMap', wait: 20)
    wait_for_logo_image
  end

  def wait_for_logo_image
    page.document.synchronize(10) do
      loaded = page.evaluate_script(<<~JS)
        (function () {
          const image = document.querySelector('.cesium-credit-logoContainer img');
          return Boolean(image && image.complete && image.naturalWidth > 0);
        })()
      JS
      raise Capybara::ExpectationNotMet, "Cesium's logo image did not load" unless loaded
    end
  end

  def add_layer(id, css)
    page.execute_script(<<~JS, id, css)
      const layer = document.createElement('div');
      layer.id = arguments[0];
      layer.style.cssText = 'position: fixed; inset: 0; z-index: 2147483647; ' + arguments[1];
      document.body.appendChild(layer);
    JS
  end

  # Which fallbacks the globe took, read from the live viewer.
  def globe_fallbacks
    page.evaluate_script(<<~JS)
      (function () {
        const viewer = window.__ebwikiGlobeViewer;
        const layer = viewer.imageryLayers.get(0);
        return {
          ellipsoidTerrain: viewer.terrainProvider.getTileDataAvailable(0, 0, 0) === undefined,
          imageryUrl: layer ? String(layer.imageryProvider.url) : ''
        };
      })()
    JS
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
      fallbacks = globe_fallbacks
      expect(fallbacks['ellipsoidTerrain']).to be(true), 'the globe kept the outside terrain'
      expect(fallbacks['imageryUrl']).to include('tile.openstreetmap.org')

      # Confirms the screen size took effect. The phone layout is 393px wide on a 390px
      # screen (a separate 3px overflow), so the browser zooms out slightly.
      expect(page.evaluate_script('window.innerWidth')).to be_within(10).of(screen[:width])
      expect(page).to have_css(author_link, text: "God's Eye View")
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

  # The logo container passes its own style walk, so a transparent image inside it
  # must be caught on the image itself.
  it 'reports the Cesium logo as hidden when only its image or link is transparent' do
    use_screen(desktop)
    load_globe_with_credits
    logo = '.cesium-credit-logoContainer'
    expect(page).to have_css("#{logo} a img", visible: :all)
    expect(logo).to be_painted_on_screen

    ["#{logo} img { opacity: 0 !important; }", "#{logo} a { opacity: 0 !important; }"].each do |rule|
      hide_with_css(rule)
      expect(logo).not_to be_painted_on_screen, "#{rule} was not detected"
      remove_hiding_css
    end

    expect(logo).to be_painted_on_screen
  end

  # A wrapped credit whose first line shows but whose second line is clipped away
  # must fail: every line of a credit has to be on screen.
  it 'reports a wrapped credit as hidden when its second line is clipped' do
    use_screen(desktop)
    load_globe_with_credits
    osm = imagery_credit_selector('osm', imagery_credits['osm'])

    first_line_shows = page.evaluate_script(<<~JS, osm)
      (function (selector) {
        const credit = document.querySelector(selector);
        const bottom = document.querySelector('.cesium-viewer-bottom');
        for (let width = 400; width >= 60 && credit.getClientRects().length < 2; width -= 5) {
          bottom.style.width = width + 'px';
        }
        if (credit.getClientRects().length < 2) return false;
        credit.scrollIntoView({ block: 'center', behavior: 'instant' });
        const firstLine = credit.getClientRects()[0];
        bottom.style.height = (firstLine.bottom - bottom.getBoundingClientRect().top) + 'px';
        bottom.style.overflow = 'hidden';
        const line = credit.getClientRects()[0];
        const hit = document.elementFromPoint(line.left + line.width / 2, line.top + line.height / 2);
        return hit === credit || credit.contains(hit);
      })(arguments[0])
    JS

    expect(first_line_shows).to be(true), 'could not wrap the credit and clip all but its first line'
    expect(osm).not_to be_painted_on_screen
  end

  # elementFromPoint looks through anything with pointer-events: none, so the check
  # turns pointer events on while it hit-tests. The same cover must then block the
  # credits when it is opaque, and must not when it is fully transparent.
  it 'reports a cover that ignores the pointer as blocking when opaque and not when transparent' do
    use_screen(desktop)
    load_globe_with_credits
    cover = <<~CSS
      body::after {
        content: ''; position: fixed; inset: 0; background: #fff; z-index: 2147483647;
        pointer-events: none; opacity: %<opacity>s;
      }
    CSS

    hide_with_css(format(cover, opacity: 1))
    ['.globe-attribution', credit_area].each do |selector|
      report = OnScreenVisibility.report(page, selector)
      expect(report.visible).to be(false), "#{selector} was reported painted under the opaque cover"
      expect(report.reason).to include('covered by body')
    end
    remove_hiding_css

    hide_with_css(format(cover, opacity: 0))
    ['.globe-attribution', credit_area].each do |selector|
      expect(selector).to be_painted_on_screen
    end
    remove_hiding_css
  end

  # A layer that paints nothing (no background, border, shadow, image or text of its
  # own) still comes back from the hit test. A reader sees straight through it, so
  # the credits must pass under it, and fail once the same layer gets a background.
  it 'looks through a layer that paints nothing, and not through the same layer once it is opaque' do
    use_screen(desktop)
    load_globe_with_credits
    page.execute_script(<<~JS)
      const layer = document.createElement('div');
      layer.id = 'spec-empty-layer';
      layer.style.cssText = 'position: fixed; inset: 0; z-index: 2147483647; background: transparent;';
      document.body.appendChild(layer);
    JS

    ['.globe-attribution', credit_area].each { |selector| expect(selector).to be_painted_on_screen }

    page.execute_script("document.getElementById('spec-empty-layer').style.background = '#fff'")
    ['.globe-attribution', credit_area].each do |selector|
      report = OnScreenVisibility.report(page, selector)
      expect(report.visible).to be(false), "#{selector} was reported painted under the opaque layer"
      expect(report.reason).to include('covered by div#spec-empty-layer')
    end
  end

  # The hit test names an element's ::before and ::after boxes as the element
  # itself, so an opaque ::after on the element that holds a credit's text reports
  # that element as the hit. The check must still see the overlay.
  it "reports a credit as covered when its own element's ::after is drawn over it" do
    use_screen(desktop)
    load_globe_with_credits
    tagged = page.evaluate_script(<<~JS, imagery_credits['esri'])
      (function (text) {
        const container = document.querySelector('.cesium-credit-textContainer');
        const walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT);
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          if (node.textContent.includes(text)) {
            node.parentElement.setAttribute('data-spec-text-owner', 'esri');
            return true;
          }
        }
        return false;
      })(arguments[0])
    JS
    expect(tagged).to be(true), 'no text node in the credits holds the Esri credit'
    owner = '[data-spec-text-owner="esri"]'
    expect(owner).to be_painted_on_screen

    overlay = "#{owner} { position: relative !important; } " \
              "#{owner}::after { content: ''; position: absolute; inset: 0; background: %<background>s; }"

    hide_with_css(format(overlay, background: '#000'))
    report = OnScreenVisibility.report(page, owner)
    expect(report.visible).to be(false), 'a credit under its own opaque ::after was reported painted'
    expect(report.reason).to include('covered by a pseudo-element of')
    remove_hiding_css

    hide_with_css(format(overlay, background: 'transparent'))
    expect(owner).to be_painted_on_screen
    remove_hiding_css
  end

  # A phone rule that sets the attribution line's font size to 0 but keeps the
  # link's drops every credit word beside the link: that text gets no box at all.
  # The line must fail, even though the link alone still passes.
  it 'reports the attribution line as hidden on a phone when its words get no box' do
    use_screen(screens['phone'])
    load_globe_with_credits
    expect('.globe-attribution').to be_painted_on_screen

    hide_with_css('.globe-attribution { font-size: 0 !important; } ' \
                  '.globe-attribution a { font-size: 14px !important; }')

    expect('.globe-attribution a').to be_painted_on_screen
    report = OnScreenVisibility.report(page, '.globe-attribution')
    expect(report.visible).to be(false), 'the attribution line passed with its words at font-size 0'
    expect(report.reason).to include('has no painted box')
  end

  # The attribution line's credit words are plain text beside its one link. If a
  # narrow screen clips the text after the link, the line must fail even though
  # the link itself is still painted.
  it 'reports the attribution line as hidden when only its link stays visible' do
    use_screen(desktop)
    load_globe_with_credits
    expect('.globe-attribution').to be_painted_on_screen

    clipped = page.evaluate_script(<<~JS)
      (function () {
        const line = document.querySelector('.globe-attribution');
        const link = line.querySelector('a');
        line.style.whiteSpace = 'nowrap';
        line.style.overflow = 'hidden';
        line.style.boxSizing = 'content-box';
        line.style.paddingRight = '0';
        const linkEnd = link.getBoundingClientRect().right;
        line.style.width = (linkEnd - line.getBoundingClientRect().left + 1) + 'px';
        return line.scrollWidth > line.clientWidth;
      })()
    JS

    expect(clipped).to be(true), 'the text after the link was not clipped'
    expect('.globe-attribution a').to be_painted_on_screen
    report = OnScreenVisibility.report(page, '.globe-attribution')
    expect(report.visible).to be(false), 'the attribution line passed with only its link visible'
    expect(report.reason).to include('clipped by p.globe-attribution')
  end

  # A one-line credit whose right end is cut off by a clipping box must fail, even
  # though the middle of the line is still on top.
  it 'reports a credit as hidden when a clipping box cuts off the end of its line' do
    use_screen(desktop)
    load_globe_with_credits
    osm = imagery_credit_selector('osm', imagery_credits['osm'])

    middle_on_top = page.evaluate_script(<<~JS, osm)
      (function (selector) {
        const credit = document.querySelector(selector);
        const bottom = document.querySelector('.cesium-viewer-bottom');
        credit.scrollIntoView({ block: 'center', behavior: 'instant' });
        bottom.style.whiteSpace = 'nowrap';
        const line = credit.getBoundingClientRect();
        const edge = line.left + line.width * 0.7;
        bottom.style.boxSizing = 'border-box';
        bottom.style.paddingRight = '0';
        bottom.style.overflow = 'hidden';
        bottom.style.width = (edge - bottom.getBoundingClientRect().left) + 'px';
        const after = credit.getClientRects();
        if (after.length !== 1) return false;
        const box = after[0];
        const hit = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
        const middleHit = hit === credit || credit.contains(hit);
        return middleHit && bottom.getBoundingClientRect().right < box.right;
      })(arguments[0])
    JS

    expect(middle_on_top).to be(true), 'could not clip the end of the credit and keep its middle'
    report = OnScreenVisibility.report(page, osm)
    expect(report.visible).to be(false), 'a credit with its end clipped was reported painted'
    expect(report.reason).to include('clipped by div.cesium-viewer-bottom')
  end

  # display: none on the author link takes it out of the line without failing the
  # line, so the link is checked on its own.
  it 'reports the author link as hidden when CSS hides just the link' do
    use_screen(screens['phone'])
    load_globe_with_credits
    expect(author_link).to be_painted_on_screen

    hide_with_css("#{author_link} { display: none !important; }")

    report = OnScreenVisibility.report(page, author_link)
    expect(report.visible).to be(false), 'the author link passed under display: none'
    expect(report.reason).to include('display: none on a')
  end

  # A sized logo link still has a box when its image is broken or gone, so the
  # image itself must have loaded.
  it "reports Cesium's logo as missing when its image fails to load or is removed" do
    use_screen(desktop)
    load_globe_with_credits
    expect(logo_image).to be_painted_on_screen

    broken = 'data:image/png;base64,AAAA'
    page.execute_script("document.querySelector('#{logo_image}').src = '#{broken}'")
    report = OnScreenVisibility.report(page, '.cesium-credit-logoContainer')
    expect(report.visible).to be(false), 'a broken logo image was reported painted'
    expect(report.reason).to include('has no loaded image')

    page.execute_script("document.querySelector('#{logo_image}').remove()")
    expect(OnScreenVisibility.report(page, logo_image).reason).to include('no element matches')
  end

  # Text in a fully transparent colour keeps its boxes and its hits, so the colour
  # itself is checked.
  it 'reports credits as hidden when CSS makes their text colour transparent' do
    use_screen(desktop)
    load_globe_with_credits

    [
      ['.globe-attribution', '.globe-attribution { color: transparent !important; }'],
      [credit_area, "#{credit_area} * { color: transparent !important; }"],
      ['.globe-attribution',
       '.globe-attribution { -webkit-text-fill-color: transparent !important; }']
    ].each do |selector, rule|
      hide_with_css(rule)
      report = OnScreenVisibility.report(page, selector)
      expect(report.visible).to be(false), "#{rule} was not detected"
      expect(report.reason).to include('transparent text colour')
      remove_hiding_css
    end

    expect('.globe-attribution').to be_painted_on_screen
  end

  # A positioned child drawn over the line's own words covers them, even though it
  # belongs to the line.
  it 'reports the attribution line as covered when its own link is drawn over its words' do
    use_screen(desktop)
    load_globe_with_credits

    hide_with_css('.globe-attribution { position: relative !important; } ' \
                  "#{author_link} { position: absolute !important; inset: 0 !important; " \
                  'background: #fff !important; }')

    report = OnScreenVisibility.report(page, '.globe-attribution')
    expect(report.visible).to be(false), 'the line passed with its link drawn over its words'
    expect(report.reason).to include('covered by a')
  end

  # A page rule that sets pointer-events: none !important with a more specific
  # selector than the check's own must not hide an opaque cover from the hit test.
  it 'reports an opaque cover as blocking when a specific !important rule ignores the pointer' do
    use_screen(desktop)
    load_globe_with_credits
    add_layer('spec-specific-cover', 'background: #fff;')
    hide_with_css('body #spec-specific-cover { pointer-events: none !important; }')

    ['.globe-attribution', credit_area].each do |selector|
      report = OnScreenVisibility.report(page, selector)
      expect(report.visible).to be(false), "#{selector} was reported painted under the cover"
      expect(report.reason).to include('covered by div#spec-specific-cover')
    end
  end

  # A border, an outer shadow or a small ::after on a full-screen transparent layer
  # paints only where it is drawn, not over every point of the layer.
  it 'looks through a transparent layer whose border, shadow and ::after miss the credits' do
    use_screen(desktop)
    load_globe_with_credits
    add_layer('spec-framed-layer',
              'background: transparent; border: 4px solid #c00; box-shadow: 0 0 12px #000;')
    hide_with_css('#spec-framed-layer::after { content: ""; position: absolute; top: 0; left: 0; ' \
                  'width: 12px; height: 12px; background: #c00; }')

    ['.globe-attribution', credit_area].each { |selector| expect(selector).to be_painted_on_screen }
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
    expect(report.reason).to include('covered by')
  end
end
