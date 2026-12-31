# frozen_string_literal: true

# Playwright boots Rails through e2e/rails.rb. Map pages must not load OpenStreetMap
# tiles over the network; they use the same local stub as the Capybara map specs.
return unless ENV['EBWIKI_E2E'] == '1'

require Rails.root.join('spec/support/case_map_tile_stub')

Rails.application.config.after_initialize do
  MapsHelper.send(:remove_const, :CASE_MAP_TILE_URL)
  MapsHelper.const_set(:CASE_MAP_TILE_URL, CaseMapTileStub::URL_TEMPLATE)
end
