# frozen_string_literal: true

module Maps
  # The host and port of an https tile URL template, read before Leaflet fills in any
  # placeholder. {Maps::TileLayerSettings} uses it to refuse templates whose host or port would
  # change from tile to tile.
  #
  # @example
  #   authority = Maps::TileTemplateAuthority.parse('https://{s}.tiles.example:8443/{z}/{x}/{y}.png')
  #   authority.host # => "{s}.tiles.example"
  #   authority.port # => "8443"
  TileTemplateAuthority = Data.define(:host, :port)

  # Reopened to add parsing and checks to the value class above.
  class TileTemplateAuthority
    SCHEME = 'https://'
    # Placeholders Leaflet fills with tile numbers, which grow with zoom. "{s}" and "{r}" are not
    # here: Leaflet fills "{s}" from a fixed list of subdomains, and "{r}" is either empty or "@2x".
    COORDINATE_PLACEHOLDERS = %w[{z} {x} {y} {-y}].freeze

    # @param template [String] a tile URL template
    # @return [Maps::TileTemplateAuthority, nil] nil unless the template starts with https://
    def self.parse(template)
      return unless template.start_with?(SCHEME)

      authority = template.delete_prefix(SCHEME)[%r{\A[^/?]*}].sub(/\A.*@/, '')
      after_brackets = authority.sub(/\A.*\]/, '')
      port = after_brackets[/:(.*)\z/, 1]
      host = port ? authority.delete_suffix(":#{port}") : authority
      new(host:, port:)
    end

    # @return [Boolean] true when the port holds a placeholder, as in ":6553{z}"
    def placeholder_in_port?
      port.to_s.include?('{')
    end

    # @return [Boolean] true when the host holds a tile number placeholder, as in "[2001:db8::{x}]"
    def tile_number_in_host?
      COORDINATE_PLACEHOLDERS.any? { |placeholder| host.include?(placeholder) }
    end
  end
end
