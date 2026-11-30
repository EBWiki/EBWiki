# frozen_string_literal: true

require "uri"

module EbWiki
  module Archive
    class PublicLink
      SCHEMES = %w[http https].freeze

      def self.parse(url, title:)
        parsed = URI.parse(url.to_s.strip)
        return if parsed.userinfo
        return unless SCHEMES.include?(parsed.scheme)
        return if parsed.host.to_s.empty?

        {title: title.to_s.strip, url: url.to_s.strip}
      rescue URI::InvalidURIError
        nil
      end
    end
  end
end
