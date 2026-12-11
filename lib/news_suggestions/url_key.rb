# frozen_string_literal: true

require 'uri'

module NewsSuggestions
  # Reduces an article URL to a key that is the same for trivially different
  # forms of one address: scheme, "www.", letter case of the host, a trailing
  # slash, a fragment, and tracking parameters are ignored.
  module UrlKey
    TRACKING_PARAM = /\A(utm_[a-z0-9_]+|fbclid|gclid|mc_cid|mc_eid|ocid|cmpid)\z/i

    module_function

    def call(url)
      uri = URI.parse(url.to_s.strip)
      return nil unless uri.is_a?(URI::HTTP) && uri.host && !uri.host.empty?

      host = host_key(uri)
      path = uri.path.to_s.chomp('/')
      query = kept_query(uri.query)
      query ? "#{host}#{path}?#{query}" : "#{host}#{path}"
    rescue URI::InvalidURIError
      nil
    end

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
