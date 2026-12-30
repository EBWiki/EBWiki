# frozen_string_literal: true

require_relative 'request_error'

module FriendlyPhotos
  # Reads the pages out of a MediaWiki query reply. MediaWiki reports some
  # failures with HTTP 200 and an "error" object instead of pages; those are
  # raised as a RequestError named after the error code, so the search reports
  # the provider as failed rather than empty. MediaWiki's own message is never
  # used, because it can repeat the search terms.
  module MediaWikiPages
    SAFE_CODE = /\A[A-Za-z0-9_-]{1,64}\z/

    def self.from(data)
      raise RequestError, error_name(data['error']) if data.key?('error')

      pages = data.dig('query', 'pages')
      return [] if pages.nil? || pages == []
      raise RequestError, 'mediawiki_unexpected_reply' unless pages.is_a?(Hash)

      pages.values
    end

    def self.error_name(error)
      code = error.is_a?(Hash) ? error['code'].to_s : ''
      SAFE_CODE.match?(code) ? "mediawiki_#{code}" : 'mediawiki_error'
    end

    private_class_method :error_name
  end
end
