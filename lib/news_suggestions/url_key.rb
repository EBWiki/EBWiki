# frozen_string_literal: true

require 'ipaddr'
require 'uri'
require 'addressable/idna'

module NewsSuggestions
  # Reduces an article URL to a key that is the same for trivially different
  # forms of one address: scheme, "www.", letter case of the host, a trailing
  # slash, a fragment, and tracking parameters are ignored.
  module UrlKey
    TRACKING_PARAM = /\A(utm_[a-z0-9_]+|fbclid|gclid|mc_cid|mc_eid|ocid|cmpid)\z/i
    HTTP_ADDRESS = %r{\A(https?://[^/?#]*)(.*)\z}im
    ENCODED_BYTE = /%[0-9a-f]{2}/i
    UNRESERVED = /\A[A-Za-z0-9\-._~]\z/
    # Scheme and optional ASCII user info, then the host and an optional port.
    INTERNATIONAL_ORIGIN = %r{
      \A(?<start>https?://(?:[[:ascii:]&&[^@]]*@)?)(?<host>[^@:]+)(?<port>:\d*)?\z
    }ix

    module_function

    def call(url)
      uri = parse_address(clean(url))
      return nil if uri&.host.to_s.empty? || uri.port > 65_535

      host = host_key(uri)
      path = remove_dot_segments(uri.path.to_s).chomp('/')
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
      origin = parts && ascii_origin(parts[1])
      return nil unless origin

      suffix = URI::DEFAULT_PARSER.escape(parts[2].partition('#').first, /[^[:ascii:]]/)
      URI.parse((origin + suffix).gsub(ENCODED_BYTE) { |escape| canonical_escape(escape) })
    end
    private_class_method :parse_address

    # "https://bücher.example" and "https://xn--bcher-kva.example" are the
    # same address, so an internationalized host becomes its ASCII form.
    def ascii_origin(origin)
      return origin if origin.ascii_only? && origin.exclude?('%')

      parts = INTERNATIONAL_ORIGIN.match(origin)
      return nil unless parts

      host = ascii_host(parts[:host])
      return nil unless host

      "#{parts[:start]}#{host}#{parts[:port]}"
    rescue StandardError
      # A host that cannot be converted gives no key, like any broken address.
      nil
    end
    private_class_method :ascii_origin

    def ascii_host(raw)
      decoded = URI::DEFAULT_PARSER.unescape(raw).force_encoding(Encoding::UTF_8)
      return nil unless decoded.valid_encoding?

      host = Addressable::IDNA.to_ascii(decoded.unicode_normalize(:nfkc).downcase)
      labels = host.delete_suffix('.').split('.', -1)
      return nil if labels.empty? || host.bytesize > 254

      host if labels.all? { |label| label.match?(/\A(?!-)[a-z0-9-]{1,63}(?<!-)\z/i) }
    end
    private_class_method :ascii_host

    # Resolves "." and ".." path segments, so "/news/../story" is "/story".
    def remove_dot_segments(path)
      kept = []
      path.split('/', -1).each do |segment|
        case segment
        when '.' then next
        when '..' then kept.pop if kept.size > 1
        else kept << segment
        end
      end
      kept << '' if path.end_with?('/.', '/..')
      kept.join('/')
    end
    private_class_method :remove_dot_segments

    # "%73" and "s" are the same address, so escapes of unreserved characters
    # are decoded. Other escapes, such as "%2F", change the meaning and stay.
    def canonical_escape(escape)
      char = escape[1..].hex.chr
      char.match?(UNRESERVED) ? char : escape.upcase
    end
    private_class_method :canonical_escape

    def host_key(uri)
      host = ipv6_key(uri.host) || uri.host.downcase.delete_suffix('.').delete_prefix('www.')
      uri.port == uri.default_port ? host : "#{host}:#{uri.port}"
    end

    # "[2001:db8::1]" and "[2001:0db8:0:0:0:0:0:1]" are one address, so an
    # IPv6 literal is written in its shortest form.
    def ipv6_key(host)
      return nil unless host.start_with?('[') && host.end_with?(']')

      address = IPAddr.new(host[1...-1])
      "[#{address}]" if address.ipv6?
    rescue IPAddr::Error
      nil
    end
    private_class_method :ipv6_key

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
