# frozen_string_literal: true

require_relative 'error_reporter'
require_relative 'plain_text'

module FriendlyPhotos
  class CommonsRights
    API = 'https://commons.wikimedia.org/w/api.php'
    PROVIDER = 'wikimedia_commons'
    SHAPES = {
      empty: lambda { |pages|
        pages.nil? || (pages.respond_to?(:empty?) && pages.empty?)
      },
      unexpected: ->(pages) { !pages.is_a?(Hash) }
    }.freeze
    EVENTS = {
      empty: 'commons_rights_empty_response',
      unexpected: 'commons_rights_unexpected_page'
    }.freeze

    def initialize(http:, reporter:)
      @http = http
      @reporter = reporter
    end

    def call(filename)
      cleaned = filename.to_s.strip
      return if cleaned.empty?

      read(@http.get_json(API, query(cleaned)))
    end

    private

    def query(filename)
      {
        action: 'query',
        format: 'json',
        titles: "File:#{filename}",
        prop: 'imageinfo',
        iiprop: 'extmetadata'
      }
    end

    def read(data)
      shape = shape_of(data.dig('query', 'pages'))
      event = EVENTS[shape]
      return report(event) if event

      metadata(data)
    end

    def shape_of(pages)
      SHAPES.each do |name, predicate|
        return name if predicate.call(pages)
      end
      :ready
    end

    def report(event)
      @reporter.report(event: event, provider: PROVIDER)
      nil
    end

    def metadata(data)
      page = data.dig('query', 'pages').values.first
      return report(EVENTS[:unexpected]) unless page.is_a?(Hash)

      info = Array(page['imageinfo']).first
      return unless info.is_a?(Hash)

      pair(info['extmetadata'] || {})
    end

    def pair(meta)
      license = PlainText.strip(meta.dig('LicenseShortName', 'value'))
      license_url = meta.dig('LicenseUrl', 'value').to_s.strip
      return if license.empty? && license_url.empty?

      { license: license, license_url: license_url }
    end
  end
end
