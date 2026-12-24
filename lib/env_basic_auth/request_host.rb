# frozen_string_literal: true

require 'ipaddr'

module EnvBasicAuth
  # The host name to put in this login's HTTPS redirect, taken from the
  # request's own Host header only: never X-Forwarded-Host, and no fallback to
  # SERVER_NAME (servers derive that from the same header and can cut a bad
  # value into a plausible one). The port is dropped. Returns nil when the
  # header is missing or is not a host name or bracketed IPv6 address, so the
  # caller can refuse the request instead of redirecting somewhere odd.
  class RequestHost
    # Dot-separated labels of letters, digits, underscores and inner hyphens,
    # with an optional trailing dot. No empty labels, so "a..b" is rejected.
    LABEL = /[A-Za-z0-9_](?:[A-Za-z0-9_-]*[A-Za-z0-9_])?/
    NAME = /\A#{LABEL}(?:\.#{LABEL})*\.?\z/
    # Hex digits, colons and dots only: no prefix length, zone or nested brackets.
    IPV6_IN_BRACKETS = /\A\[([0-9A-Fa-f:.]{2,45})\]\z/
    MAX_LENGTH = 255
    PORT_SUFFIX = /:\d*\z/

    def self.for(env)
      parse(env['HTTP_HOST'])
    end

    def self.parse(raw)
      host = raw.to_s.strip.sub(PORT_SUFFIX, '')
      return nil if host.empty? || host.length > MAX_LENGTH

      host if host.match?(NAME) || ipv6_literal?(host)
    end

    # "[2001:db8::1]" yes; "[a:b]", "[:::]", "[abc]", "[::1/64]",
    # "[fe80::1%eth0]" and "[[::1]]" no.
    def self.ipv6_literal?(host)
      inner = host[IPV6_IN_BRACKETS, 1]
      return false unless inner&.include?(':')

      IPAddr.new(inner).ipv6?
    rescue IPAddr::InvalidAddressError
      false
    end
    private_class_method :ipv6_literal?
  end
end
