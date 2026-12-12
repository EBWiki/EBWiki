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
    UNRESERVED = /\A[A-Za-z0-9\-._~]\z/

    module_function

    def call(url)
      uri = parse_address(clean(url))
      return nil if uri&.host.to_s.empty?

      host = host_key(uri)
      path = uri.path.to_s.chomp('/')
      query = kept_query(uri.query)
      query ? "#{host}#{path}?#{query}" : "#{host}#{path}"
    rescue URI::InvalidURIError, EncodingError, ArgumentError
      # Broken bytes or a malformed address: no key, so the article is skipped.
      nil
    end

    # The address as UTF-8, or blank when it has bytes that cannot be read.
    # A string in another known encoding, such as ISO-8859-1, is transcoded;
    # binary and UTF-8 strings must already be valid UTF-8.
    def clean(value)
      url = value.to_s
      url = if [Encoding::UTF_8, Encoding::BINARY].include?(url.encoding)
              url.dup.force_encoding(Encoding::UTF_8)
            else
              url.encode(Encoding::UTF_8)
            end
      url.valid_encoding? ? url.strip : ''
    rescue EncodingError
      ''
    end

    def parse_address(url)
      parts = HTTP_ADDRESS.match(url)
      return nil unless parts && parts[1].ascii_only?

      suffix = URI::DEFAULT_PARSER.escape(parts[2].partition('#').first, /[^[:ascii:]]/)
      URI.parse((parts[1] + suffix).gsub(ENCODED_BYTE) { |escape| canonical_escape(escape) })
    end
    private_class_method :parse_address

    # "%73" and "s" are the same address, so escapes of unreserved characters
    # are decoded. Other escapes, such as "%2F", change the meaning and stay.
    def canonical_escape(escape)
      char = escape[1..].hex.chr
      char.match?(UNRESERVED) ? char : escape.upcase
    end
    private_class_method :canonical_escape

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
