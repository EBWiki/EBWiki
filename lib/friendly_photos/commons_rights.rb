# frozen_string_literal: true

require_relative 'plain_text'

module FriendlyPhotos
  # Looks up the license and rights link of Commons files. Several files are
  # asked for in one request, so a slow Commons costs one timeout, not one per
  # file. Each requested name is matched to its page through the "normalized"
  # list MediaWiki returns, never by rewriting titles locally, so two files
  # whose names only differ in ways MediaWiki keeps apart never share rights.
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

    def initialize(http:, reporter:)
      @http = http
      @reporter = reporter
    end

    def call(filename)
      call_many([filename])[filename.to_s.strip]
    end

    # Returns { requested filename => { license:, license_url: } } for each
    # file that has rights recorded. Files without rights are left out, and a
    # malformed record only loses its own file's rights.
    def call_many(filenames)
      names = filenames.map { |name| name.to_s.strip }.reject(&:empty?).uniq.first(MAX_TITLES)
      return {} if names.empty?

      read(@http.get_json(API, query(names)), names)
    end

    private

    def query(names)
      {
        action: 'query',
        format: 'json',
        titles: names.map { |name| title_for(name) }.join('|'),
        prop: 'imageinfo',
        iiprop: 'extmetadata'
      }
    end

    def title_for(name)
      "File:#{name}"
    end

    def read(data, names)
      pages = data.dig('query', 'pages')
      event = EVENTS[shape_of(pages)]
      return report(event) if event

      by_title = rights_by_title(pages.values)
      renamed = normalized_titles(data)
      names.each_with_object({}) do |name, found|
        rights = by_title[renamed.fetch(title_for(name), title_for(name))]
        found[name] = rights if rights
      end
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

    def normalized_titles(data)
      Array(data.dig('query', 'normalized')).each_with_object({}) do |entry, renamed|
        from, to = entry.values_at('from', 'to') if entry.is_a?(Hash)
        renamed[from] = to if present_string?(from) && present_string?(to)
      end
    end

    def rights_by_title(pages)
      pages.each_with_object({}) do |page, by_title|
        next report(EVENTS[:unexpected]) unless titled?(page)

        rights = rights_for(page)
        by_title[page['title']] = rights if rights
      end
    end

    def titled?(page)
      page.is_a?(Hash) && present_string?(page['title'])
    end

    def present_string?(value)
      value.is_a?(String) && !value.strip.empty?
    end

    def rights_for(page)
      info = Array(page['imageinfo']).first
      meta = info['extmetadata'] if info.is_a?(Hash)
      pair(meta) if meta.is_a?(Hash)
    rescue StandardError
      report(EVENTS[:unexpected])
      nil
    end

    def pair(meta)
      license = PlainText.strip(value(meta, 'LicenseShortName'))
      license_url = value(meta, 'LicenseUrl').to_s.strip
      return if license.empty? && license_url.empty?

      { license: license, license_url: license_url }
    end

    # A field that isn't the usual { "value" => "text" } object counts as
    # missing, so an object or list never becomes a license label.
    def value(meta, field)
      entry = meta[field]
      text = entry['value'] if entry.is_a?(Hash)
      text if text.is_a?(String)
    end
  end
end
