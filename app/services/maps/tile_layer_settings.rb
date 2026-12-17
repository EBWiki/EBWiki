# frozen_string_literal: true

module Maps
  # Where the case map loads its background tiles from, and the credit it must show.
  #
  # The default is OpenStreetMap's own tile server, used as its tile policy asks: the single
  # https host with no a/b/c subdomains, and a visible credit linking to the copyright page.
  # A different tile server can be set with CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION,
  # for example a paid provider in production or a local stub in tests. While the tiles come
  # from OpenStreetMap, its credit and copyright link always show: CASE_MAP_TILE_ATTRIBUTION
  # replaces the credit only for tiles from another host.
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
    # OpenStreetMap's own hosts. Its tile policy requires its credit wherever its tiles show.
    OPENSTREETMAP_HOST = /(?:\A|\.)openstreetmap\.org\z/i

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
      attribution_html = DEFAULT_ATTRIBUTION if openstreetmap?(url_template.to_s)
      super
    end

    # @return [Boolean] true when the tiles come from one of OpenStreetMap's own hosts
    def openstreetmap?(template = url_template)
      host = https_host(expand(template, SAMPLE_VALUES))
      host.present? && host.match?(OPENSTREETMAP_HOST)
    end

    private

    def validate_template!(template)
      check_characters!(template)
      check_fragment!(template)
      check_host!(template)
      check_authority!(template)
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

    def check_host!(template)
      return if secure_or_local?(template)

      raise InvalidTemplate, 'tile URL must start with https:// or be a path on this site'
    end

    # Leaflet fills placeholders for each tile, so a port built from one, such as
    # "https://tiles.example:6553{z}/...", could pass the sample check below and still leave the
    # valid range at a higher zoom. Tile numbers in the host have the same problem: one digit
    # passes, but a real tile number can outgrow the four hex digits of a bracketed IPv6 segment
    # in "https://[2001:db8::{x}]/...". A fixed host and port are checked once and hold for every
    # tile.
    def check_authority!(template)
      authority = TileTemplateAuthority.parse(template)
      return unless authority

      if authority.placeholder_in_port?
        raise InvalidTemplate, 'tile URL port must be a fixed number, not a placeholder'
      end
      return unless authority.tile_number_in_host?

      raise InvalidTemplate, 'tile URL host must not contain {z}, {x}, {y} or {-y}'
    end

    def check_placeholders!(template)
      missing = PLACEHOLDERS.reject { |placeholder| template.include?(placeholder) }
      raise InvalidTemplate, "tile URL is missing #{missing.join(', ')}" if missing.any?

      unsupported = template.scan(/\{[^}]*\}/).uniq - SUPPORTED_PLACEHOLDERS
      return if unsupported.empty?

      raise InvalidTemplate,
            "tile URL has placeholders Leaflet cannot fill: #{unsupported.join(', ')}"
    end

    # The prefix checks allow "https://:443/{z}/{x}/{y}.png", which expands to an address with no
    # host. Expanding the template with sample tile numbers catches that and anything else that
    # is not a real https address, such as credentials before the host or a port browsers refuse.
    # Both expansions must reach the same host, so "{r}" in the host name cannot send
    # high-density screens elsewhere, and a path on this site must stay one: "/{r}/..." becomes
    # "//..." on an ordinary screen, which browsers read as another host.
    def check_sample_address!(template)
      expansions = [SAMPLE_VALUES, RETINA_SAMPLE_VALUES].map { |values| expand(template, values) }
      return if local_path?(template) ? stays_local?(expansions) : same_https_host?(expansions)

      raise InvalidTemplate,
            'tile URL must expand to a path on this site or an https address with a host'
    end

    def expand(template, values)
      template.gsub(/\{[^}]*\}/, values)
    end

    def stays_local?(addresses)
      addresses.all? { |address| local_path?(address) }
    end

    def same_https_host?(addresses)
      hosts = addresses.map { |address| https_host(address) }
      hosts.all?(&:present?) && hosts.uniq.one?
    end

    def https_host(address)
      uri = URI.parse(address)
      return unless uri.is_a?(URI::HTTPS) && uri.userinfo.nil? && BrowserPorts.usable?(uri.port)
      return unless uri.host.present? && BrowserHost.valid?(uri.host)

      uri.host
    rescue URI::InvalidURIError
      nil
    end

    def secure_or_local?(template)
      template.start_with?('https://') || local_path?(template)
    end

    def local_path?(template)
      template.start_with?('/') && !template.start_with?('//')
    end
  end
end
