# frozen_string_literal: true

module Maps
  # The host and port of an https tile URL template, read before Leaflet fills in any
  # placeholder. {Maps::TileLayerSettings} uses it to refuse templates whose host or port would
  # change from tile to tile.
  #
  # @example
  #   authority = Maps::TileTemplateAuthority.parse('https://tile.example:8443/{z}/{x}/{y}.png')
  #   authority.host # => "tile.example"
  #   authority.port # => "8443"
  TileTemplateAuthority = Data.define(:host, :port)

  # Reopened to add parsing and checks to the value class above.
  class TileTemplateAuthority
    SCHEME = 'https://'
    # Placeholders that would make the host change from tile to tile: tile numbers, and "{s}",
    # which Leaflet fills from a list of subdomains. "{r}" is not here: the sample expansion
    # checks that it leaves the host unchanged.
    HOST_PLACEHOLDERS = %w[{s} {z} {x} {y} {-y}].freeze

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

    # @return [Boolean] true when a written port is not digits, such as ":" or ":abc"
    def non_numeric_port?
      !port.nil? && !port.match?(/\A\d+\z/)
    end

    # @return [Boolean] true when the host holds a changing placeholder, as in "{s}.tiles.example"
    def placeholder_in_host?
      HOST_PLACEHOLDERS.any? { |placeholder| host.include?(placeholder) }
    end
  end
end
