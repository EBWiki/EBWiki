# frozen_string_literal: true

module EnvBasicAuth
  # The host name to put in this login's HTTPS redirect, taken from the
  # request's own Host header only: never X-Forwarded-Host, and no fallback to
  # SERVER_NAME (servers derive that from the same header and can cut a bad
  # value into a plausible one). The port is dropped. Returns nil when the
  # header is missing or is not a host name or bracketed IPv6 address, so the
  # caller can refuse the request instead of redirecting somewhere odd.
  class RequestHost
    # Letters, digits, hyphens, underscores and dots; an optional trailing dot.
    NAME = /\A[A-Za-z0-9_](?:[A-Za-z0-9_.-]*[A-Za-z0-9_])?\.?\z/
    IPV6 = /\A\[[0-9A-Fa-f.]*:[0-9A-Fa-f:.]*\]\z/
    PORT_SUFFIX = /:\d*\z/

    def self.for(env)
      parse(env['HTTP_HOST'])
    end

    def self.parse(raw)
      host = raw.to_s.strip.sub(PORT_SUFFIX, '')
      return nil if host.empty?

      host if host.match?(NAME) || host.match?(IPV6)
    end
  end
end
