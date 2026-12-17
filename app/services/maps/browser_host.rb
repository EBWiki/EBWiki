# frozen_string_literal: true

module Maps
  # Whether a browser will accept a host name that ends in a number.
  #
  # Ruby's URI parser accepts "192.168.1.256" or "tiles.256" as ordinary host names, but the
  # URL standard browsers follow reads any host whose last label is a number as an IPv4 address,
  # and refuses the whole URL when that address is invalid. A tile URL like that would fail on
  # every tile, and the OpenStreetMap fallback would never run. This follows the standard's
  # "ends in a number" checker and IPv4 parser, keeping only whether parsing succeeds.
  #
  # @see https://url.spec.whatwg.org/#concept-ipv4-parser
  #
  # @example
  #   Maps::BrowserHost.valid?('tile.openstreetmap.org') # => true
  #   Maps::BrowserHost.valid?('192.168.1.256')          # => false
  module BrowserHost
    PREFIXES = { '0x' => 16, '0X' => 16 }.freeze
    DIGITS = { 8 => /\A[0-7]*\z/, 10 => /\A[0-9]*\z/, 16 => /\A\h*\z/ }.freeze

    # @param host [String] a host name as a URL parser reads it, without brackets or port
    # @return [Boolean] false only when a browser would read the host as an invalid IPv4 address
    def self.valid?(host)
      return true if host.start_with?('[') || !ends_in_number?(host)

      !ipv4_address(host).nil?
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
    private_class_method :in_range?, :labels, :split_radix
  end
end
