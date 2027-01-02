# frozen_string_literal: true

module Maps
  # Where the case map loads its background tiles from, and the credit it must show.
  #
  # The default is OpenStreetMap's own tile server, used as its tile policy asks: the single
  # https host with no a/b/c subdomains, and a visible credit linking to the copyright page.
  # A different tile server can be set with CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION,
  # for example a paid provider in production. While the tiles come from OpenStreetMap, its credit
  # and copyright link always show: CASE_MAP_TILE_ATTRIBUTION replaces the credit only for tiles
  # from another host. Leaflet renders CASE_MAP_TILE_ATTRIBUTION as live HTML, so treat it as
  # trusted HTML set only by operators with deployment access.
  #
  # @see https://operations.osmfoundation.org/policies/tiles/
  #
  # @example
  #   Maps::TileLayerSettings.from_env.url_template
  #   # => "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
  TileLayerSettings = Data.define(:url_template, :attribution_html)

  # Reopened to add constants and validation to the value class above.
  class TileLayerSettings
    # Raised when a tile URL template is unsafe or cannot be used by Leaflet. The message is
    # logged and reported, and the address can carry a provider token, so it must never repeat
    # any part of the setting.
    class InvalidTemplate < ArgumentError; end

    DEFAULT_URL = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'
    DEFAULT_ATTRIBUTION =
      '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
    PLACEHOLDERS = %w[{z} {x} {y}].freeze
    # Every placeholder Leaflet's tile layer fills in. Any other makes Leaflet throw while
    # drawing tiles, so the map would show no pins.
    # @see https://leafletjs.com/reference.html#tilelayer-url-template
    SUPPORTED_PLACEHOLDERS = %w[{z} {x} {y} {-y} {s} {r}].freeze
    # Browsers read a backslash as a slash and drop tabs and newlines, so a template could load
    # tiles from a host other than the one it seems to name. Spaces and control characters are
    # never needed in a template.
    UNSAFE_CHARACTERS = /[\\\s[:cntrl:]]/
    # Browsers never send what follows "#" to the server, so "/tiles.png#{z}/{x}/{y}" would
    # request the same image for every tile.
    FRAGMENT_MARKER = '#'
    # OpenStreetMap's own hosts. Its tile policy requires its credit wherever its tiles show.
    OPENSTREETMAP_HOST = /(?:\A|\.)openstreetmap\.org\z/i

    # @param env [#[]] where to read CASE_MAP_TILE_URL and CASE_MAP_TILE_ATTRIBUTION
    # @return [Maps::TileLayerSettings]
    # @raise [InvalidTemplate] when CASE_MAP_TILE_URL is set but unusable, or a setting that is
    #   read holds broken text
    def self.from_env(env = ENV)
      url = read_setting(env, 'CASE_MAP_TILE_URL')
      return default unless url

      new(url_template: url,
          attribution_html: read_setting(env, 'CASE_MAP_TILE_ATTRIBUTION') || DEFAULT_ATTRIBUTION)
    end

    # A blank setting counts as unset. Bytes that are not valid in the text's encoding are refused
    # here, because `presence` raises a plain ArgumentError on them, which would break the page.
    def self.read_setting(env, name)
      value = env[name]
      return value.presence if value.nil? || value.valid_encoding?

      raise InvalidTemplate, "#{name} is not valid #{value.encoding}"
    end
    private_class_method :read_setting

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
      host = TileTemplateExpansion.new(template).host
      host.present? && host.delete_suffix('.').match?(OPENSTREETMAP_HOST)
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
      return if template.start_with?('https://')

      raise InvalidTemplate, 'tile URL must start with https://'
    end

    # Leaflet fills placeholders for each tile, so a port built from one, such as
    # "https://tiles.example:6553{z}/...", could pass the sample check below and still leave the
    # valid range at a higher zoom. Tile numbers in the host have the same problem: one digit
    # passes, but a real tile number can outgrow the four hex digits of a bracketed IPv6 segment
    # in "https://[2001:db8::{x}]/...". "{s}" in the host would spread tiles over several hosts.
    # A fixed host and port are checked once and hold for every tile.
    def check_authority!(template)
      authority = TileTemplateAuthority.parse(template)
      return unless authority

      check_authority_port!(authority)
      return unless authority.placeholder_in_host?

      raise InvalidTemplate, 'tile URL host must not contain {s}, {z}, {x}, {y} or {-y}'
    end

    def check_authority_port!(authority)
      if authority.placeholder_in_port?
        raise InvalidTemplate, 'tile URL port must be a fixed number, not a placeholder'
      end
      return unless authority.non_numeric_port?

      raise InvalidTemplate, 'tile URL port must be a fixed number'
    end

    def check_placeholders!(template)
      missing = PLACEHOLDERS.reject { |placeholder| template.include?(placeholder) }
      raise InvalidTemplate, "tile URL is missing #{missing.join(', ')}" if missing.any?

      return if (template.scan(/\{[^}]*\}/) - SUPPORTED_PLACEHOLDERS).empty?

      raise InvalidTemplate,
            'tile URL has a placeholder Leaflet cannot fill ' \
            "(it fills only #{SUPPORTED_PLACEHOLDERS.join(', ')})"
    end

    # The prefix check allows "https://:443/{z}/{x}/{y}.png", which expands to an address with no
    # host. Expanding the template with sample tile numbers catches that and anything else that
    # is not a real https address, such as credentials before the host or a port browsers refuse.
    # Both expansions must reach the same host, so "{r}" in the host name cannot send
    # high-density screens elsewhere.
    def check_sample_address!(template)
      return if TileTemplateExpansion.new(template).safe?

      raise InvalidTemplate, 'tile URL must expand to an https address with a host'
    end
  end
end
