# frozen_string_literal: true

require 'uri'

module NewsSuggestions
  # Reduces an article URL to a key that is the same for trivially different
  # forms of one address: scheme, "www.", letter case of the host, a trailing
  # slash, a fragment, and tracking parameters are ignored.
  module UrlKey
    TRACKING_PARAM = /\A(utm_[a-z0-9_]+|fbclid|gclid|mc_cid|mc_eid|ocid|cmpid)\z/i
    HTTP_ADDRESS = %r{\A(https?://[^/?#]*)(.*)\z}im
    ENCODED_BYTE = /%[0-9a-f]{2}/i

    module_function

    def call(url)
      uri = parse_address(url)
      return nil if uri&.host.to_s.empty?

      host = host_key(uri)
      path = uri.path.to_s.chomp('/')
      query = kept_query(uri.query)
      query ? "#{host}#{path}?#{query}" : "#{host}#{path}"
    rescue URI::InvalidURIError
      nil
    end

    def parse_address(url)
      parts = HTTP_ADDRESS.match(url.to_s.strip)
      return nil unless parts && parts[1].ascii_only?

      suffix = parts[2].partition('#').first
      suffix = URI::DEFAULT_PARSER.escape(suffix, /[^[:ascii:]]/)
      URI.parse(parts[1] + suffix.gsub(ENCODED_BYTE, &:upcase))
    end
    private_class_method :parse_address

    def host_key(uri)
      host = uri.host.downcase.delete_prefix('www.')
      uri.port == uri.default_port ? host : "#{host}:#{uri.port}"
    end

    def kept_query(query)
      pairs = query.to_s.split('&').reject do |pair|
        pair.empty? || pair.partition('=').first.match?(TRACKING_PARAM)
      end
      return nil if pairs.empty?

      groups = pairs.group_by { |pair| pair.partition('=').first }
      groups.sort_by(&:first).flat_map(&:last).join('&')
    end
  end
end
