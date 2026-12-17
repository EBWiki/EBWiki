# frozen_string_literal: true

module Maps
  # Where the case map loads its background tiles from, and the credit it must show.
  #
  # The default is OpenStreetMap's own tile server, used as its tile policy asks: the single
  # https host with no a/b/c subdomains, and a visible credit linking to the copyright page.
  # CASE_MAP_TILE_URL can point the map at tiles served by this site instead, such as the local
  # stub the browser tests use. Tiles from another provider are not supported yet; see GKT-2295.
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
    # Every placeholder Leaflet's tile layer fills in. Any other makes Leaflet throw while
    # drawing tiles, so the map would show no pins.
    # @see https://leafletjs.com/reference.html#tilelayer-url-template
    SUPPORTED_PLACEHOLDERS = %w[{z} {x} {y} {-y} {s} {r}].freeze
    # Browsers read a backslash as a slash and drop tabs and newlines, so "/\host/..." would
    # load tiles from another host. Spaces and control characters are never needed in a template.
    UNSAFE_CHARACTERS = /[\\\s[:cntrl:]]/
    # Browsers never send what follows "#" to the server, so "/tiles.png#{z}/{x}/{y}" would
    # request the same image for every tile.
    FRAGMENT_MARKER = '#'
    # Tile numbers used to expand a template into real addresses before accepting it. Leaflet
    # fills {r} with "@2x" on high-density screens and leaves it empty elsewhere, so the template
    # is checked both ways.
    SAMPLE_VALUES = { '{z}' => '1', '{x}' => '1', '{y}' => '1', '{-y}' => '1', '{s}' => 'a',
                      '{r}' => '' }.freeze
    RETINA_SAMPLE_VALUES = SAMPLE_VALUES.merge('{r}' => '@2x').freeze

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

    # OpenStreetMap's own template is the one https address allowed. Any other template must be
    # a path on this site.
    def validate_template!(template)
      return if template == DEFAULT_URL

      check_characters!(template)
      check_fragment!(template)
      check_local_path!(template)
      check_placeholders!(template)
      check_sample_address!(template)
    end

    def check_characters!(template)
      return unless template.match?(UNSAFE_CHARACTERS)

      raise InvalidTemplate, 'tile URL must not contain spaces, backslashes or control characters'
    end

    def check_fragment!(template)
      return unless template.include?(FRAGMENT_MARKER)

      raise InvalidTemplate, 'tile URL must not contain #, as browsers never send what follows it'
    end

    def check_local_path!(template)
      return if local_path?(template)

      raise InvalidTemplate, 'tile URL must be a path on this site, such as /tiles/{z}/{x}/{y}.png'
    end

    def check_placeholders!(template)
      missing = PLACEHOLDERS.reject { |placeholder| template.include?(placeholder) }
      raise InvalidTemplate, "tile URL is missing #{missing.join(', ')}" if missing.any?

      unsupported = template.scan(/\{[^}]*\}/).uniq - SUPPORTED_PLACEHOLDERS
      return if unsupported.empty?

      raise InvalidTemplate,
            "tile URL has placeholders Leaflet cannot fill: #{unsupported.join(', ')}"
    end

    # Expands the template with sample tile numbers, with "{r}" empty and as "@2x", and checks
    # that both are still paths on this site. "/{r}/..." becomes "//..." on an ordinary screen,
    # which browsers read as another host.
    def check_sample_address!(template)
      expansions = [SAMPLE_VALUES, RETINA_SAMPLE_VALUES].map do |values|
        template.gsub(/\{[^}]*\}/, values)
      end
      return if expansions.all? { |address| local_path?(address) }

      raise InvalidTemplate,
            'tile URL must stay a path on this site once its placeholders are filled'
    end

    def local_path?(template)
      template.start_with?('/') && !template.start_with?('//')
    end
  end
end
