# frozen_string_literal: true

module Maps
  # A tile URL template filled in with sample tile numbers, the way Leaflet fills it for each
  # tile. {Maps::TileLayerSettings} uses it to check where a template's tiles would really load
  # from, rather than trusting how the template looks before its placeholders are filled.
  #
  # Leaflet fills "{r}" with "@2x" on high-density screens and leaves it empty elsewhere, so a
  # template is expanded both ways.
  #
  # @see https://leafletjs.com/reference.html#tilelayer-url-template
  #
  # @example
  #   expansion = Maps::TileTemplateExpansion.new('https://tiles.example/{z}/{x}/{y}{r}.png')
  #   expansion.host  # => "tiles.example"
  #   expansion.safe? # => true
  TileTemplateExpansion = Data.define(:template)

  # Reopened to add the sample values and checks to the value class above.
  class TileTemplateExpansion
    SAMPLE_VALUES = { '{z}' => '1', '{x}' => '1', '{y}' => '1', '{-y}' => '1', '{s}' => 'a',
                      '{r}' => '' }.freeze
    RETINA_SAMPLE_VALUES = SAMPLE_VALUES.merge('{r}' => '@2x').freeze
    PLACEHOLDER = /\{[^}]*\}/

    # @param value [String]
    # @return [Boolean] true for a path on this site; "//..." is another host to a browser
    def self.local_path?(value)
      value.start_with?('/') && !value.start_with?('//')
    end

    # @param address [String] a filled-in tile address
    # @return [String, nil] its host when it is an https address a browser would load as written:
    #   no credentials, a port browsers allow and a host browsers accept; otherwise nil
    def self.https_host(address)
      uri = URI.parse(address)
      return unless uri.is_a?(URI::HTTPS) && uri.userinfo.nil? && BrowserPorts.usable?(uri.port)
      return unless uri.host.present? && BrowserHost.valid?(uri.host)

      uri.host
    rescue URI::InvalidURIError
      nil
    end

    # @return [Array<String>] the template filled in for an ordinary and a high-density screen
    def addresses
      [SAMPLE_VALUES, RETINA_SAMPLE_VALUES].map { |values| template.to_s.gsub(PLACEHOLDER, values) }
    end

    # @return [String, nil] the https host the tiles load from, or nil when there is none
    def host
      self.class.https_host(addresses.first)
    end

    # A path on this site must stay one once filled in ("/{r}/..." becomes "//..." on an
    # ordinary screen). An https template must reach one valid host on both kinds of screen, so
    # "{r}" in the host name cannot send high-density screens elsewhere.
    #
    # @return [Boolean]
    def safe?
      return addresses.all? { |address| self.class.local_path?(address) } if local?

      hosts = addresses.map { |address| self.class.https_host(address) }
      hosts.all?(&:present?) && hosts.uniq.one?
    end

    # @return [Boolean] true when the template is a path on this site
    def local?
      self.class.local_path?(template.to_s)
    end
  end
end
