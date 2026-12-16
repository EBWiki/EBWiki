# frozen_string_literal: true

module Maps
  # Where the case map loads its background tiles from, and the credit it must show.
  #
  # The default is OpenStreetMap's own tile server, used as its tile policy asks: the single
  # https host with no a/b/c subdomains, and a visible credit linking to the copyright page.
  # A different tile server can be set with CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION,
  # for example a paid provider in production or a local stub in tests.
  #
  # @see https://operations.osmfoundation.org/policies/tiles/
  #
  # @example
  #   Maps::TileLayerSettings.from_env.url_template
  #   # => "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
  TileLayerSettings = Data.define(:url_template, :attribution_html)

  # Reopened to add constants and validation to the value class above.
  class TileLayerSettings
    # Raised when a tile URL template is unsafe or cannot be used by Leaflet.
    class InvalidTemplate < ArgumentError; end

    DEFAULT_URL = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
    DEFAULT_ATTRIBUTION =
      '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    PLACEHOLDERS = %w[{z} {x} {y}].freeze
    # Browsers read a backslash as a slash and drop tabs and newlines, so "/\host/..." would
    # load tiles from another host. Spaces and control characters are never needed in a template.
    UNSAFE_CHARACTERS = /[\\\s[:cntrl:]]/

    # @param env [#[]] where to read CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION
    # @return [Maps::TileLayerSettings]
    # @raise [InvalidTemplate] when CASE_MAP_TILE_URL is set but unusable
    def self.from_env(env = ENV)
      url = env['CASE_MAP_TILE_URL'].presence
      return default unless url

      new(url_template: url,
          attribution_html: env['CASE_MAP_TILE_ATTRIBUTION'].presence || DEFAULT_ATTRIBUTION)
    end

    # Like {.from_env}, but an unusable CASE_MAP_TILE_URL falls back to {.default} and is reported,
    # so a bad setting costs the map its custom tiles rather than breaking the pages that show it.
    #
    # @param env [#[]] where to read CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION
    # @param logger [#warn]
    # @param error_reporter [#report] receives the {InvalidTemplate} as a handled error
    # @return [Maps::TileLayerSettings]
    def self.from_env_or_default(env = ENV, logger: Rails.logger, error_reporter: Rails.error)
      from_env(env)
    rescue InvalidTemplate => e
      logger.warn("CASE_MAP_TILE_URL ignored, using OpenStreetMap: #{e.message}")
      error_reporter.report(e, handled: true, severity: :warning)
      default
    end

    # @return [Maps::TileLayerSettings] OpenStreetMap's tile server and credit
    def self.default
      new(url_template: DEFAULT_URL, attribution_html: DEFAULT_ATTRIBUTION)
    end

    def initialize(url_template:, attribution_html:)
      validate_template!(url_template.to_s)
      super
    end

    private

    def validate_template!(template)
      if template.match?(UNSAFE_CHARACTERS)
        raise InvalidTemplate, 'tile URL must not contain spaces, backslashes or control characters'
      end

      unless secure_or_local?(template)
        raise InvalidTemplate, 'tile URL must start with https:// or be a path on this site'
      end

      missing = PLACEHOLDERS.reject { |placeholder| template.include?(placeholder) }
      return if missing.empty?

      raise InvalidTemplate, "tile URL is missing #{missing.join(', ')}"
    end

    def secure_or_local?(template)
      return true if template.start_with?('https://')

      template.start_with?('/') && !template.start_with?('//')
    end
  end
end
