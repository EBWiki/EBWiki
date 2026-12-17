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

  around do |example|
    original_app = Capybara.app
    Capybara.app = CaseMapTileStub.app
    example.run
  ensure
    Capybara.app = original_app
  end

  before { stub_const('MapsHelper::CASE_MAP_TILE_URL', CaseMapTileStub::URL_TEMPLATE) }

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

  before do
    create(:case, title: 'Houston case').update_columns(latitude: 29.8159954, longitude: -95.9617495)
    create(:case, title: 'Case without a location').update_columns(latitude: nil, longitude: nil)
  end

  it 'draws tiles and one marker per located case on /maps' do
    visit '/maps'

    map = find('#map-container[data-case-map-state="ready"]')
    expect(map['data-marker-count']).to eq('2')
    expect(page).to have_css('img.leaflet-tile-loaded[src^="/tiles/"]', minimum: 1)
    expect(page).to have_css('.leaflet-marker-icon[title="New York case"]')
    expect(page).to have_css('.leaflet-marker-icon[title="Houston case"]')
    expect(page).to have_no_css('.leaflet-marker-icon[title="Case without a location"]')
    expect(page).to have_link('OpenStreetMap', href: 'https://www.openstreetmap.org/copyright')
    save_evidence('maps_index')
  end

  it 'draws the map without loading anything from other sites' do
    visit '/maps'

    expect(page).to have_css('#map-container[data-case-map-state="ready"]')
    # The layout loads CKEditor from its CDN. The driver resolves no other host, so the script
    # fails at once and the map does not wait on it.
    expect(page.evaluate_script('typeof window.CKEDITOR')).to eq('undefined')
  end

  it 'keeps the pins on their cities when the map is dragged one world width sideways' do
    visit '/maps'
    map = find('#map-container[data-case-map-state="ready"]')
    page.scroll_to(map, align: :center)
    page.execute_script('EBWiki.CaseMap.maps[0].setZoom(1, { animate: false })')
    world_width = page.evaluate_script('EBWiki.CaseMap.maps[0].getPixelWorldBounds().getSize().x')

    # The center is read while the button is still held, so Leaflet's inertia after the release
    # cannot move the view before the check.
    pointer = page.driver.browser.action
    pointer.move_to(map.native).click_and_hold.move_by(world_width, 0).perform
    page.evaluate_async_script('requestAnimationFrame(() => requestAnimationFrame(arguments[0]))')
    center_longitude = page.evaluate_script('EBWiki.CaseMap.maps[0].getCenter().lng')
    pointer.release.perform

    # Without maxBounds the view would sit one world west, about 360 degrees from the pins.
    expect(center_longitude).to be_between(-180, 180)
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
end
