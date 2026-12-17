# frozen_string_literal: true

# View helpers for the case map. The data comes from the Maps services; these helpers only
# shape it for the templates in app/views/maps.
module MapsHelper
  # Public case points for the 3D globe, cached for 12 hours.
  def public_case_points
    Rails.cache.fetch('public_case_points', expires_in: 12.hours) do
      Maps::PublicCasePoints.call
    end
  end

  # Data attributes the browser code reads from a map container.
  #
  # @param settings [Maps::TileLayerSettings]
  # @return [Hash{Symbol => String}] for the `data:` option of a tag helper
  def case_map_data_attributes(settings = Maps::TileLayerSettings.from_env_or_default)
    {
      tile_url: settings.url_template,
      tile_attribution: settings.attribution_html,
      marker_icon_url: asset_path('leaflet/marker-icon.png'),
      marker_icon_retina_url: asset_path('leaflet/marker-icon-2x.png'),
      marker_shadow_url: asset_path('leaflet/marker-shadow.png')
    }
  end
end
