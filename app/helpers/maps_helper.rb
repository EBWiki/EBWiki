# frozen_string_literal: true

# View helpers for the case map. The data comes from the Maps services; these helpers only
# shape it for the templates in app/views/maps.
module MapsHelper
  # OpenStreetMap's own tile server, used as its tile policy asks: the single https host with no
  # a/b/c subdomains, and a visible credit linking to the copyright page. Tiles from another
  # provider are not supported yet; see GKT-2295.
  #
  # @see https://operations.osmfoundation.org/policies/tiles/
  CASE_MAP_TILE_URL = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
  CASE_MAP_TILE_ATTRIBUTION =
    '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'

  # Data attributes the browser code reads from a map container. The tile URL is read when this
  # is called, so the browser tests can point it at their local tile stub with stub_const.
  #
  # @return [Hash{Symbol => String}] for the `data:` option of a tag helper
  def case_map_data_attributes
    {
      tile_url: CASE_MAP_TILE_URL,
      tile_attribution: CASE_MAP_TILE_ATTRIBUTION,
      marker_icon_url: asset_path('leaflet/marker-icon.png'),
      marker_icon_retina_url: asset_path('leaflet/marker-icon-2x.png'),
      marker_shadow_url: asset_path('leaflet/marker-shadow.png')
    }
  end

  # The pin for one case, or nil when the case has no location.
  #
  # @param this_case [Case]
  # @return [Maps::CasePin, nil]
  def case_location_pin(this_case)
    Maps::CasePin.for_case(this_case, url_helpers: self)
  end
end
