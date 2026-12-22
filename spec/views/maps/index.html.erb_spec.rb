# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'maps/index.html.erb', type: :view do
  let(:pins) do
    [{ lat: 42.65, lng: -73.75, title: 'John Doe', city: 'Albany', url: '/cases/john-doe' }]
  end

  before { assign(:case_pins, pins) }

  it 'tells people to click the pins' do
    render

    expect(rendered).to match(/Click on the map pins below to learn more/m)
  end

  it 'renders a labelled map container with its settings' do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('CASE_MAP_TILE_URL').and_return(nil)

    render

    container = Capybara.string(rendered).find('#map-container')
    expect(container['data-case-map']).to eq('true')
    expect(container['aria-label']).to eq('Map of 1 case')
    expect(container['data-tile-url']).to eq(Maps::TileLayerSettings::DEFAULT_URL)
    expect(container['data-marker-icon-url']).to match(%r{leaflet/marker-icon.*\.png})
  end

  it 'embeds the pins as JSON' do
    render

    json = Capybara.string(rendered).find('script[data-case-map-pins]', visible: :all).text(:all)
    expect(JSON.parse(json)).to eq(pins.map(&:stringify_keys))
  end
end
