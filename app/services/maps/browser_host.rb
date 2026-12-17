# frozen_string_literal: true

require 'ipaddr'

module Maps
  # Whether a browser will accept the host of a tile URL that Ruby's URI parser accepted.
  #
  # Ruby's URI parser follows RFC 3986, which is looser than the URL standard browsers follow. A
  # tile URL whose host the browser refuses fails on every tile, and the OpenStreetMap fallback
  # never runs, so such a host is refused here. Three kinds of host are accepted:
  #
  # - A domain name made of ASCII letters, digits, hyphens and underscores. Browsers decode
  #   percent signs and convert "xn--" labels before checking a domain, and refuse it when that
  #   fails. Ruby cannot repeat either step the way browsers do, and no tile server needs them, so
  #   a percent sign, any other character, or an "xn--" label refuses the host.
  # - An IPv4 address in any form the URL standard allows. The standard reads any host whose last
  #   label is a number as an IPv4 address and refuses the URL when that address is invalid, so
  #   "192.168.1.256" and "tiles.256" are refused.
  # - An IPv6 address in brackets, without a zone. RFC 3986 also allows future address formats
  #   such as "[v1.example]", which browsers refuse.
  #
  # @see https://url.spec.whatwg.org/#host-parsing
  # @see https://url.spec.whatwg.org/#concept-ipv4-parser
  #
  # @example
  #   Maps::BrowserHost.valid?('tile.openstreetmap.org') # => true
  #   Maps::BrowserHost.valid?('192.168.1.256')          # => false
  #   Maps::BrowserHost.valid?('tiles.%32%35%36')        # => false
  module BrowserHost
    PREFIXES = { '0x' => 16, '0X' => 16 }.freeze
    DIGITS = { 8 => /\A[0-7]*\z/, 10 => /\A[0-9]*\z/, 16 => /\A\h*\z/ }.freeze
    # One label of a domain name this check can vouch for.
    PLAIN_LABEL = /\A[a-z0-9_-]+\z/i
    # Labels a browser decodes from Punycode, refusing the host when that fails.
    ENCODED_LABEL = /\Axn--/i

    # @param host [String] a host as Ruby's URI parser reads it: brackets kept, port removed
    # @return [Boolean] true when a browser accepts the host as it is written
    def self.valid?(host)
      return ipv6_literal?(host) if host.start_with?('[')
      return false unless plain_domain?(host)

      !ends_in_number?(host) || !ipv4_address(host).nil?
    end

    # @return [Boolean] true for "[...]" holding an IPv6 address with no zone
    def self.ipv6_literal?(host)
      inner = host.delete_prefix('[').delete_suffix(']')
      return false unless host.end_with?(']') && inner.match?(/\A[\h:.]+\z/)

      IPAddr.new(inner).ipv6?
    rescue IPAddr::InvalidAddressError
      false
    end

    # @return [Boolean] true when every label is plain ASCII and none is Punycode
    def self.plain_domain?(host)
      labels(host).all? { |label| label.match?(PLAIN_LABEL) && !label.match?(ENCODED_LABEL) }
    end

    # @return [Boolean] true when the URL standard reads the host as an IPv4 address
    def self.ends_in_number?(host)
      last = labels(host).last.to_s
      last.match?(/\A[0-9]+\z/) || !ipv4_number(last).nil?
    end

    # @return [Integer, nil] the address as one number, or nil when the standard refuses it
    def self.ipv4_address(host)
      numbers = labels(host).map { |part| ipv4_number(part) }
      return unless in_range?(numbers)

      *leading, last = numbers
      last + leading.each_with_index.sum { |number, index| number * (256**(3 - index)) }
    end

    # One to four numbers, every one but the last a byte, and the last filling what is left.
    def self.in_range?(numbers)
      return false if numbers.empty? || numbers.size > 4 || numbers.include?(nil)

      *leading, last = numbers
      leading.all? { |number| number <= 255 } && last < 256**(5 - numbers.size)
    end

    # @return [Integer, nil] the value of one dotted part, read as decimal, octal (leading 0) or
    #   hex (leading 0x), or nil when it is not a number
    def self.ipv4_number(part)
      return if part.empty?

      digits, radix = split_radix(part)
      return 0 if digits.empty?
      return unless digits.match?(DIGITS.fetch(radix))

      digits.to_i(radix)
    end

    # The standard drops one empty label after a trailing dot.
    def self.labels(host)
      parts = host.split('.', -1)
      parts.pop if parts.size > 1 && parts.last.empty?
      parts
    end

    def self.split_radix(part)
      prefix = part[0, 2]
      return [part[2..], PREFIXES[prefix]] if part.size >= 2 && PREFIXES.key?(prefix)
      return [part[1..], 8] if part.size >= 2 && part.start_with?('0')

      [part, 10]
    end
    private_class_method :in_range?, :labels, :split_radix, :ipv6_literal?, :plain_domain?
  end
end
