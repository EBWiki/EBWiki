# frozen_string_literal: true

module Maps
  # Which network ports a browser will fetch tile images from.
  #
  # Browsers refuse a fixed list of ports used by other protocols, such as 25 for mail or 6000
  # for X11, even though they are in the valid range. A tile server on one of them never
  # delivers a tile, and nothing on the page reports why. This list is Chromium's restricted
  # ports (net/base/port_util.cc, read 2026-12-17) plus 4190 and 6679, which the Fetch standard's
  # bad-port list was asked to add. Refusing a port a browser might allow is harmless: the map
  # falls back to OpenStreetMap.
  #
  # @see https://fetch.spec.whatwg.org/#port-blocking
  #
  # @example
  #   Maps::BrowserPorts.usable?(443)  # => true
  #   Maps::BrowserPorts.usable?(6000) # => false
  module BrowserPorts
    VALID = (1..65_535)
    BLOCKED = [
      1, 7, 9, 11, 13, 15, 17, 19, 20, 21, 22, 23, 25, 37, 42, 43, 53, 69, 77, 79, 87, 95, 101, 102,
      103, 104, 109, 110, 111, 113, 115, 117, 119, 123, 135, 137, 139, 143, 161, 179, 389, 427, 465,
      512, 513, 514, 515, 526, 530, 531, 532, 540, 548, 554, 556, 563, 587, 601, 636, 989, 990, 993,
      995, 1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000, 6566, 6665, 6666, 6667, 6668,
      6669, 6679, 6697, 10_080
    ].to_set.freeze

    # @param port [Integer, nil]
    # @return [Boolean] true when the port is in range and not one browsers refuse
    def self.usable?(port)
      VALID.cover?(port) && BLOCKED.exclude?(port)
    end
  end
end
