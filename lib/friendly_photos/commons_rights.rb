# frozen_string_literal: true

require_relative 'plain_text'

module FriendlyPhotos
  # Looks up the license and rights link of Commons files. Several files are
  # asked for in one request, so a slow Commons costs one timeout, not one per
  # file. Results are keyed by CommonsRights.key, because MediaWiki returns
  # titles with spaces where the request may have used underscores.
  class CommonsRights
    API = 'https://commons.wikimedia.org/w/api.php'
    PROVIDER = 'wikimedia_commons'
    MAX_TITLES = 50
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

    def self.key(filename)
      name = filename.to_s.strip.sub(/\AFile:/i, '').tr('_', ' ').squeeze(' ').strip
      name.empty? ? name : name[0].upcase + name[1..]
    end

    def initialize(http:, reporter:)
      @http = http
      @reporter = reporter
    end

    def call(filename)
      call_many([filename])[self.class.key(filename)]
    end

    # Returns { CommonsRights.key(filename) => { license:, license_url: } }
    # for each file that has rights recorded. Files without rights are left out.
    def call_many(filenames)
      names = filenames.map { |name| name.to_s.strip }.reject(&:empty?).uniq.first(MAX_TITLES)
      return {} if names.empty?

      read(@http.get_json(API, query(names)))
    end

    private

    def query(names)
      {
        action: 'query',
        format: 'json',
        titles: names.map { |name| "File:#{name}" }.join('|'),
        prop: 'imageinfo',
        iiprop: 'extmetadata'
      }
    end

    def read(data)
      pages = data.dig('query', 'pages')
      event = EVENTS[shape_of(pages)]
      return report(event) if event

      pages.values.each_with_object({}) { |page, found| add(found, page) }
    end

    def shape_of(pages)
      SHAPES.each do |name, predicate|
        return name if predicate.call(pages)
      end
      :ready
    end

    def report(event)
      @reporter.report(event: event, provider: PROVIDER)
      {}
    end

    def add(found, page)
      return report(EVENTS[:unexpected]) unless page.is_a?(Hash)

      info = Array(page['imageinfo']).first
      rights = pair(info['extmetadata'] || {}) if info.is_a?(Hash)
      found[self.class.key(page['title'])] = rights if rights
    end

    def pair(meta)
      license = PlainText.strip(meta.dig('LicenseShortName', 'value'))
      license_url = meta.dig('LicenseUrl', 'value').to_s.strip
      return if license.empty? && license_url.empty?

      { license: license, license_url: license_url }
    end
  end
end
