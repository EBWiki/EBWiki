# frozen_string_literal: true

# Serves a blank map tile at /tiles/{z}/{x}/{y}.png for browser tests.
#
# OpenStreetMap's tile policy forbids automated clients from loading its tiles, so the case map
# system specs replace the map's tile settings with {CaseMapTileStub.settings} instead.
module CaseMapTileStub
  # A 1x1 grey PNG.
  PNG = Base64.decode64(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGM4c/cMAATuAnZHRCEGAAAAAElFTkSuQmCC'
  ).freeze
  URL_TEMPLATE = '/tiles/{z}/{x}/{y}.png'
  # The two values the map reads from {Maps::TileLayerSettings}. The real class only takes
  # https:// addresses, so it cannot hold this local path.
  Settings = Data.define(:url_template, :attribution_html)

  # @return [CaseMapTileStub::Settings] this stub's tiles with OpenStreetMap's credit
  def self.settings
    Settings.new(url_template: URL_TEMPLATE, attribution_html: Maps::TileLayerSettings::DEFAULT_ATTRIBUTION)
  end

  TILE_APP = lambda do |_env|
    [200, { 'content-type' => 'image/png', 'cache-control' => 'no-store' }, [PNG]]
  end

  # The Rails application with /tiles served by the stub. Memoized so Capybara boots one
  # server for every example instead of one each.
  #
  # @return [Rack::Builder]
  def self.app
    @app ||= begin
      tile_app = TILE_APP
      Rack::Builder.new do
        map('/tiles') { run tile_app }
        run Rails.application
      end
    end
  end
end
