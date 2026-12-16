# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MapsHelper, type: :helper do
  describe '#case_map_data_attributes' do
    it 'passes the tile settings and fingerprinted marker images to the browser' do
      settings = Maps::TileLayerSettings.new(url_template: '/tiles/{z}/{x}/{y}.png',
                                             attribution_html: 'Local tiles')

      data = helper.case_map_data_attributes(settings)

      expect(data).to include(tile_url: '/tiles/{z}/{x}/{y}.png', tile_attribution: 'Local tiles')
      expect(data[:marker_icon_url]).to match(%r{\A/assets/leaflet/marker-icon.*\.png\z})
      expect(data[:marker_icon_retina_url]).to match(%r{\A/assets/leaflet/marker-icon-2x.*\.png\z})
      expect(data[:marker_shadow_url]).to match(%r{\A/assets/leaflet/marker-shadow.*\.png\z})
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
