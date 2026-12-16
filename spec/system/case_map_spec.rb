# frozen_string_literal: true

require 'rails_helper'

# End-to-end checks of the case map in a real browser (headless Chrome).
#
# Tiles come from CaseMapTileStub, never from OpenStreetMap. Screenshots are saved to
# tmp/screenshots for the pull request evidence.
RSpec.describe 'Case map', type: :system do
  def chrome_available?
    %w[google-chrome google-chrome-stable chromium chromium-browser].any? do |binary|
      system('which', binary, out: File::NULL, err: File::NULL)
    end
  end

  def save_evidence(name)
    FileUtils.mkdir_p(Rails.root.join('tmp/screenshots'))
    page.save_screenshot(Rails.root.join("tmp/screenshots/#{name}.png").to_s)
  end

  around do |example|
    original_app = Capybara.app
    original_tile_url = ENV.fetch('CASE_MAP_TILE_URL', nil)
    Capybara.app = CaseMapTileStub.app
    ENV['CASE_MAP_TILE_URL'] = CaseMapTileStub::URL_TEMPLATE
    example.run
  ensure
    Capybara.app = original_app
    ENV['CASE_MAP_TILE_URL'] = original_tile_url
    WebMock.disable_net_connect!
  end

  before do
    unless chrome_available?
      raise 'Chrome is required for the case map system specs in CI' if ENV['CI']

      skip 'Chrome is not installed on this machine'
    end

    WebMock.disable_net_connect!(allow_localhost: true)
    driven_by :selenium, using: :headless_chrome, screen_size: [1280, 800]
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
    save_evidence('case_location_map')
  end
end
