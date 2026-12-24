# frozen_string_literal: true

module EnvBasicAuth
  # The host name to put in the HTTPS redirect, taken from the request's own
  # Host header (or SERVER_NAME), never from X-Forwarded-Host. The port is
  # dropped. Returns nil when no usable host name is present, so the caller
  # can refuse the request instead of redirecting to "https:///path".
  class RequestHost
    NAME = /\A[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?\z/
    IPV6 = /\A\[[0-9A-Fa-f:.]+\]\z/
    PORT_SUFFIX = /:\d*\z/

    def self.for(env)
      [env['HTTP_HOST'], env['SERVER_NAME']].each do |raw|
        host = parse(raw)
        return host if host
      end
      nil
    end

    def self.parse(raw)
      value = raw.to_s.strip
      return nil if value.empty?

      host = bare_ipv6?(value) ? "[#{value}]" : value.sub(PORT_SUFFIX, '')
      host if host.match?(NAME) || host.match?(IPV6)
    end

    # An IPv6 address without brackets, as SERVER_NAME can hold it.
    def self.bare_ipv6?(value)
      !value.start_with?('[') && value.count(':') > 1
    end
    private_class_method :bare_ipv6?
  end
end
