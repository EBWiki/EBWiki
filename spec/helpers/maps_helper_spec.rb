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
end
