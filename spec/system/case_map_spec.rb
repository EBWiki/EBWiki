# frozen_string_literal: true

require 'rails_helper'

# End-to-end checks of the case map in a real browser (headless Chrome).
#
# Tiles come from CaseMapTileStub, never from OpenStreetMap. Screenshots are saved to
# tmp/screenshots for the pull request evidence.
RSpec.describe 'Case map', type: :system do
  def save_evidence(name)
    FileUtils.mkdir_p(Rails.root.join('tmp/screenshots'))
    page.save_screenshot(Rails.root.join("tmp/screenshots/#{name}.png").to_s)
  end

  # Puts the element in the middle of the window, so wheel input over it can scroll either way.
  def centre_in_window(selector)
    page.execute_script("arguments[0].scrollIntoView({ block: 'center' })", find(selector))
  end

  # Sends real mouse wheel input with the pointer over the element's centre.
  def wheel_over(selector, delta_y)
    origin = Selenium::WebDriver::WheelActions::ScrollOrigin.element(find(selector).native)
    page.driver.browser.action.scroll_from(origin, 0, delta_y).perform
  end

  def map_zoom
    page.evaluate_script('EBWiki.CaseMap.maps[0].getZoom()')
  end

  def window_scroll
    page.evaluate_script('window.scrollY')
  end

  # Swipes one finger up over the element, as a reader on a phone does to scroll down. The swipe
  # starts below the element's centre, so it misses the pin.
  def swipe_up_over(selector, distance)
    finger = Selenium::WebDriver::Interactions.pointer(:touch, name: 'finger')
    page.driver.browser.action(devices: [finger])
        .move_to(find(selector).native, 0, 60)
        .pointer_down(:left)
        .move_by(0, -distance)
        .pointer_up(:left)
        .perform
  end

  # Spreads two fingers apart over the element, as a reader on a phone does to zoom the page. Both
  # fingers start below the element's centre, so they miss the pin.
  def pinch_out_over(selector, distance)
    element = find(selector).native
    fingers = %w[left_finger right_finger].map do |name|
      Selenium::WebDriver::Interactions.pointer(:touch, name: name)
    end
    actions = page.driver.browser.action(devices: fingers)
    { 'left_finger' => -1, 'right_finger' => 1 }.each do |name, side|
      actions.move_to(element, side * 20, 60, device: name).pointer_down(:left, device: name)
    end
    { 'left_finger' => -1, 'right_finger' => 1 }.each do |name, side|
      actions.move_by(side * distance, 0, device: name)
    end
    fingers.each { |finger| actions.pointer_up(:left, device: finger.name) }
    actions.perform
  end

  # Adds room below the page, so a case page can scroll whatever the size of the window.
  def make_page_scrollable
    page.execute_script("document.body.style.paddingBottom = '2000px'")
  end

  # Tells Chrome whether it has a touch screen, so pages see a coarse pointer.
  def emulate_touch_screen(enabled)
    page.driver.browser.execute_cdp('Emulation.setTouchEmulationEnabled',
                                    enabled: enabled, maxTouchPoints: 5)
  end

  # Drags with the mouse, starting below the element's centre so the drag misses the pin.
  # A positive distance pulls the map to the right, which moves the view west.
  def drag_sideways(selector, distance)
    page.driver.browser.action
        .move_to(find(selector).native, 0, 60)
        .click_and_hold
        .move_by(distance, 0)
        .release
        .perform
  end

  def map_centre
    page.evaluate_script('Object.values(EBWiki.CaseMap.maps[0].getCenter())')
  end

  def map_longitude
    page.evaluate_script('EBWiki.CaseMap.maps[0].getCenter().lng')
  end

  def map_west_edge
    page.evaluate_script('EBWiki.CaseMap.maps[0].getBounds().getWest()')
  end

  # Waits until the block's value differs from the given one, and returns the new value.
  def wait_for_change(from)
    value = from
    Timeout.timeout(Capybara.default_max_wait_time) do
      sleep 0.05 while (value = yield) == from
    end
    value
  end

  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
  end

  # CASE_MAP_TILE_URL only takes https:// addresses, so the local stub replaces the settings here.
  before do
    allow(Maps::TileLayerSettings).to receive(:from_env_or_default).and_return(CaseMapTileStub.settings)
  end

  before do
    unless ChromeLocator.new.available?
      raise 'Chrome is required for the case map system specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    driven_by CaseMapChromeDriver::NAME
  end

  let!(:new_york_case) do
    create(:case, title: 'New York case').tap do |record|
      record.update_columns(latitude: 40.7573862, longitude: -73.9881256)
    end
  end

  let!(:unlocated_case) do
    create(:case, title: 'Case without a location').tap do |record|
      record.update_columns(latitude: nil, longitude: nil)
    end
  end

  before do
    create(:case, title: 'Houston case').update_columns(latitude: 29.8159954, longitude: -95.9617495)
  end

  it 'draws tiles and one marker per located case on /maps' do
    visit '/maps'

    map = find('#map-container[data-case-map-state="ready"]')
    expect(map['data-marker-count']).to eq('2')
    expect(page).to have_css('img.leaflet-tile-loaded[src^="/tiles/"]', minimum: 1)
    expect(page).to have_css('.leaflet-marker-icon[title="New York case"]')
    expect(page).to have_css('.leaflet-marker-icon[title="Houston case"]')
    expect(page).to have_no_css('.leaflet-marker-icon[title="Case without a location"]')
    expect(page).to have_css('.ebwiki-map-credit')
    expect(page).to have_link('OpenStreetMap', href: 'https://www.openstreetmap.org/copyright')
    save_evidence('maps_index')
  end

  it 'loads /maps without script errors in the browser console' do
    visit '/maps'

    expect(page).to have_css('#map-container[data-case-map-state="ready"]')
    expect(BrowserConsoleErrors.read(page).messages).to be_empty
  end

  it 'scrolls a case page under the mouse wheel without zooming its map, and keeps the zoom buttons' do
    visit "/cases/#{new_york_case.slug}"
    find('#case-location-map[data-case-map-state="ready"]')
    make_page_scrollable
    centre_in_window('#case-location-map')
    zoom_before = map_zoom
    scroll_before = window_scroll

    wheel_over('#case-location-map', 200)

    expect(wait_for_change(scroll_before) { window_scroll }).to be > scroll_before
    sleep 0.5 # longer than Leaflet's wheel debounce and zoom animation
    expect(map_zoom).to eq(zoom_before)

    find('#case-location-map .leaflet-control-zoom-in').click
    expect(wait_for_change(zoom_before) { map_zoom }).to eq(zoom_before + 1)
  end

  it 'lets a touch swipe over a case page map scroll the page and leaves the map where it was' do
    emulate_touch_screen(true)
    visit "/cases/#{new_york_case.slug}"
    find('#case-location-map[data-case-map-state="ready"]')
    make_page_scrollable
    centre_in_window('#case-location-map')
    centre_before = map_centre
    scroll_before = window_scroll

    swipe_up_over('#case-location-map', 200)

    expect(wait_for_change(scroll_before) { window_scroll }).to be > scroll_before
    expect(map_centre).to eq(centre_before)
  ensure
    emulate_touch_screen(false)
  end

  it 'leaves a two-finger pinch over a case page map to the page' do
    emulate_touch_screen(true)
    visit "/cases/#{new_york_case.slug}"
    find('#case-location-map[data-case-map-state="ready"]')
    centre_in_window('#case-location-map')
    zoom_before = map_zoom
    page_scale = -> { page.evaluate_script('window.visualViewport.scale') }
    scale_before = page_scale.call

    pinch_out_over('#case-location-map', 80)

    # The page zooming shows the pinch was delivered, so an unmoved map means something.
    expect(wait_for_change(scale_before) { page_scale.call }).to be > scale_before
    sleep 0.5 # longer than Leaflet's zoom animation
    expect(map_zoom).to eq(zoom_before)
    # 'auto' lets the browser handle the pinch. Leaflet narrows it when the map takes pinches.
    expect(find('#case-location-map').style('touch-action')).to eq('touch-action' => 'auto')
  ensure
    emulate_touch_screen(false)
  end

  it 'stops a mouse drag of a case page map at the edge of the world' do
    aleutian_case = create(:case, title: 'Aleutian case').tap do |record|
      record.update_columns(latitude: 51.88, longitude: -179.9)
    end
    visit "/cases/#{aleutian_case.slug}"
    find('#case-location-map[data-case-map-state="ready"]')
    centre_in_window('#case-location-map')
    longitude_before = map_longitude

    # The map sits in the right-hand column, so both drags stay short enough to end in the window.
    drag_sideways('#case-location-map', -150)

    expect(wait_for_change(longitude_before) { map_longitude }).to be > longitude_before

    drag_sideways('#case-location-map', 220)
    sleep 0.5 # longer than the glide Leaflet adds after a drag

    expect(map_west_edge).to be_within(0.001).of(-180)
  end

  it 'zooms the /maps map under the mouse wheel' do
    visit '/maps'
    find('#map-container[data-case-map-state="ready"]')
    centre_in_window('#map-container')
    zoom_before = map_zoom

    wheel_over('#map-container', -300)

    expect(wait_for_change(zoom_before) { map_zoom }).to be > zoom_before
  end

  it 'shows a case page with no location without any map' do
    visit "/cases/#{unlocated_case.slug}"

    expect(page).to have_title(/Case without a location/)
    expect(page).to have_no_css('#map-container')
    expect(page).to have_no_css('#case-location-map')
    expect(page.evaluate_script('typeof window.L')).to eq('undefined')
    save_evidence('case_page')
  end

  it 'draws the map without loading anything from other sites' do
    visit '/maps'

    expect(page).to have_css('#map-container[data-case-map-state="ready"]')
    # The layout loads CKEditor from its CDN. The driver resolves no other host, so the script
    # fails at once and the map does not wait on it.
    expect(page.evaluate_script('typeof window.CKEDITOR')).to eq('undefined')
  end

  it "stops at the world's west edge when the map is dragged past the antimeridian" do
    visit '/maps'
    map = find('#map-container[data-case-map-state="ready"]')
    page.scroll_to(map, align: :center)
    # At zoom 3 the world is 2048 pixels wide, wider than the map, so the edge can be reached.
    # Leaflet pans back inside maxBounds after the zoom; done here without animation, so the
    # drag starts from a settled view.
    page.execute_script(<<~JS)
      const map = EBWiki.CaseMap.maps[0];
      map.setZoom(3, { animate: false });
      map.panInsideBounds(map.options.maxBounds, { animate: false });
    JS

    # The edge is read while the button is still held, so Leaflet's snap back after the release
    # cannot hide a drag that went past it.
    pointer = page.driver.browser.action
    pointer.move_to(map.native).click_and_hold.move_by(600, 0).perform
    page.evaluate_async_script('requestAnimationFrame(() => requestAnimationFrame(arguments[0]))')
    west_edge = page.evaluate_script('EBWiki.CaseMap.maps[0].getBounds().getWest()')
    pointer.release.perform

    # Without maxBounds the view would show about 100 degrees past the antimeridian, where the
    # pins of the world copy there would be missing.
    expect(west_edge).to be >= -180.5
  end

  it 'draws the world once when zoomed all the way out' do
    visit '/maps'
    find('#map-container[data-case-map-state="ready"]')
    page.execute_script('EBWiki.CaseMap.maps[0].setZoom(0, { animate: false })')

    # At zoom 0 the whole world is one 256-pixel tile, narrower than the map. Wrapped tiles
    # would repeat it, without pins, on both sides.
    expect(page).to have_css('img.leaflet-tile[src="/tiles/0/0/0.png"]', count: 1)
    expect(page).to have_css('.leaflet-marker-icon, .marker-cluster', minimum: 1)
  end

  it 'moves keyboard focus into a popup opened with Enter, and back to the pin on Escape' do
    visit '/maps'
    pin = find('.leaflet-marker-icon[title="New York case"]')

    pin.send_keys(:enter)

    expect(page).to have_css('.leaflet-popup-content a', text: 'New York case')
    expect(page.evaluate_script('document.activeElement.textContent')).to eq('New York case')

    page.driver.browser.action.send_keys(:escape).perform

    expect(page).to have_no_css('.leaflet-popup-content')
    expect(page.evaluate_script('document.activeElement.getAttribute("title")')).to eq('New York case')
  end

  it 'opens a popup that links to the case page' do
    visit '/maps'

    find('.leaflet-marker-icon[title="New York case"]').click

    within('.leaflet-popup-content') do
      expect(page).to have_link('New York case', href: "/cases/#{new_york_case.slug}")
      expect(page).to have_text('Albany')
    end
    save_evidence('maps_popup')

    click_link 'New York case'
    expect(page).to have_current_path("/cases/#{new_york_case.slug}")
  end

  it 'draws a one-pin location map on a case page' do
    visit "/cases/#{new_york_case.slug}"

    map = find('#case-location-map[data-case-map-state="ready"]')
    expect(map['data-marker-count']).to eq('1')
    expect(page).to have_css('#case-location-map .leaflet-marker-icon[title="New York case"]')
    expect(page).to have_no_css('#map-container')
    expect(page).to have_css('.ebwiki-map-credit')
    expect(page).to have_link('OpenStreetMap', href: 'https://www.openstreetmap.org/copyright')
    expect(BrowserConsoleErrors.read(page).messages).to be_empty
    save_evidence('case_location_map')
  end
end
