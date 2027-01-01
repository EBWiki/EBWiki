# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MapsHelper, type: :helper do
  describe '#case_map_data_attributes' do
    it "passes OpenStreetMap's tiles, its credit and the fingerprinted marker images to the browser" do
      data = helper.case_map_data_attributes

      expect(data[:tile_url]).to eq('https://tile.openstreetmap.org/{z}/{x}/{y}.png')
      expect(data[:tile_attribution]).to include('href="https://www.openstreetmap.org/copyright"')
      expect(data[:marker_icon_url]).to match(%r{\A/assets/leaflet/marker-icon.*\.png\z})
      expect(data[:marker_icon_retina_url]).to match(%r{\A/assets/leaflet/marker-icon-2x.*\.png\z})
      expect(data[:marker_shadow_url]).to match(%r{\A/assets/leaflet/marker-shadow.*\.png\z})
    end

    it 'reads the tile URL when called, so a test can swap in a local tile server' do
      stub_const('MapsHelper::CASE_MAP_TILE_URL', '/tiles/{z}/{x}/{y}.png')

      expect(helper.case_map_data_attributes[:tile_url]).to eq('/tiles/{z}/{x}/{y}.png')
    end
  end

  describe '#case_location_pin' do
    it 'returns a pin for a case with coordinates' do
      this_case = create(:case, title: 'Located')

      expect(helper.case_location_pin(this_case)).to have_attributes(title: 'Located',
                                                                     url: "/cases/#{this_case.slug}")
    end

    it 'returns nil for a case without coordinates' do
      this_case = create(:case)
      this_case.update_columns(latitude: nil, longitude: nil)

      expect(helper.case_location_pin(this_case)).to be_nil
    end
  end
end
