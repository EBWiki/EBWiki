# frozen_string_literal: true

# Playwright boots Rails through e2e/rails.rb. Map pages must not load OpenStreetMap
# tiles over the network; they use the same local stub as the Capybara map specs.
require Rails.root.join('lib/ebwiki_e2e')

return unless EbwikiE2e.maps_stub_enabled?

require Rails.root.join('spec/support/case_map_tile_stub')

Rails.application.config.to_prepare do
  next unless EbwikiE2e.maps_stub_enabled?

  if MapsHelper.const_defined?(:CASE_MAP_TILE_URL)
    MapsHelper.send(:remove_const,
                    :CASE_MAP_TILE_URL)
  end
  MapsHelper.const_set(:CASE_MAP_TILE_URL, CaseMapTileStub::URL_TEMPLATE)
end
