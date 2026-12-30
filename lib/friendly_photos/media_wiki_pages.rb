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

      # A search that matched nothing has "batchcomplete" and no "query".
      return [] if data.key?('batchcomplete') && !data.key?('query')

      listed(data['query'])
    end

    # Any other reply without a readable list of pages is a failed search.
    def self.listed(query)
      pages = query['pages'] if query.is_a?(Hash)
      return [] if pages == []
      return pages.values if pages.is_a?(Hash) && pages.values.all?(Hash)

      raise RequestError, 'mediawiki_unexpected_reply'
    end

    def self.error_name(error)
      code = error.is_a?(Hash) ? error['code'].to_s : ''
      SAFE_CODE.match?(code) ? "mediawiki_#{code}" : 'mediawiki_error'
    end

    private_class_method :listed, :error_name
  end
end
