# frozen_string_literal: true

# Serves a blank map tile at /tiles/{z}/{x}/{y}.png for browser tests.
#
# OpenStreetMap's tile policy forbids automated clients from loading its tiles, so the case map
# system specs point the map at this stub by replacing MapsHelper::CASE_MAP_TILE_URL instead.
module CaseMapTileStub
  # A 1x1 grey PNG.
  PNG = Base64.decode64(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGM4c/cMAATuAnZHRCEGAAAAAElFTkSuQmCC'
  ).freeze
  URL_TEMPLATE = '/tiles/{z}/{x}/{y}.png'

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
