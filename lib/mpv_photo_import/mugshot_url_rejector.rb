# frozen_string_literal: true

require 'cgi'
require 'uri'

require_relative 'text_fragments'

module MpvPhotoImport
  # Mirrors PhotoFinder::MugshotFilter blocked host and text fragments (case-photo-finder branch).
  module MugshotUrlRejector
    BLOCKED_HOST_FRAGMENTS = %w[
      mugshot
      mugshots
      arrests.org
      jailbase
      bustednews
      whosarrested
      inmate
      booking
      vincentmugshots
      findmugshots
    ].freeze

    BLOCKED_TEXT_FRAGMENTS = [
      'mugshot',
      'mug shot',
      'booking photo',
      'booking photograph',
      'jail photo',
      'inmate photo',
      'arrest photo',
      'perp walk',
      'county jail',
      'sheriff booking'
    ].freeze

    module_function

    def rejected?(image_url, source_page_url: nil, context_text: '')
      haystack = [context_text, url_text(image_url), url_text(source_page_url)].join(' ').downcase
      uri_host = host_fragment(image_url) + host_fragment(source_page_url)

      TextFragments.haystack_includes_any?(uri_host, BLOCKED_HOST_FRAGMENTS) ||
        TextFragments.haystack_includes_any?(haystack, BLOCKED_TEXT_FRAGMENTS)
    end

    def url_text(url)
      return '' if url.blank?

      uri = URI.parse(url.to_s)
      [decoded(uri.path), decoded(uri.query)].compact.join(' ').downcase
    rescue URI::InvalidURIError
      decoded(url.to_s).downcase
    end

    def decoded(value)
      return '' if value.blank?

      CGI.unescape(value.to_s)
    rescue ArgumentError
      value.to_s
    end
    private_class_method :decoded
    private_class_method :url_text

    def host_fragment(url)
      return '' if url.blank?

      URI.parse(url.to_s).host.to_s.downcase
    rescue URI::InvalidURIError
      url.to_s.downcase
    end
    private_class_method :host_fragment
  end
end
