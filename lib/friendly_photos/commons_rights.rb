# frozen_string_literal: true

require 'timeout'
require_relative 'plain_text'

module FriendlyPhotos
  # Looks up the license and rights link of Commons files. Each file has its
  # own request, so a reply can never give one file another's rights, and all
  # the requests share one time limit, so a slow Commons cannot hold up the
  # search once per file. A reply that is not clearly about the requested file
  # leaves that file's license unresolved.
  class CommonsRights
    API = 'https://commons.wikimedia.org/w/api.php'
    PROVIDER = 'wikimedia_commons'
    # Seconds for all the requests of one call together.
    TIME_LIMIT = 8
    # Nothing but spaces of any kind and invisible format characters.
    BLANK = /\A[[:space:]\p{Cf}]*\z/
    SHAPES = {
      empty: lambda { |pages|
        pages.nil? || (pages.respond_to?(:empty?) && pages.empty?)
      },
      unexpected: ->(pages) { !pages.is_a?(Hash) }
    }.freeze
    EVENTS = {
      empty: 'commons_rights_empty_response',
      unexpected: 'commons_rights_unexpected_page',
      failed: 'commons_rights_lookup_failed'
    }.freeze

    def initialize(http:, reporter:)
      @http = http
      @reporter = reporter
    end

    def call(filename)
      call_many([filename])[filename.to_s.strip]
    end

    # Returns { requested filename => { license:, license_url: } } for each
    # file that has rights recorded. A file without rights, or whose request
    # failed or was not answered within TIME_LIMIT, is left out.
    def call_many(filenames)
      names = filenames.map { |name| name.to_s.strip }.grep_v(BLANK).uniq
      found = {}
      Timeout.timeout(TIME_LIMIT) { names.each { |name| look_up(name, found) } }
      found
    rescue Timeout::Error => e
      report(EVENTS[:failed], error: e)
      found
    end

    private

    def look_up(name, found)
      title = "File:#{name}"
      rights = read(@http.get_json(API, query(title)), title)
      found[name] = rights if rights
    rescue StandardError => e
      report(EVENTS[:failed], error: e)
    end

    def query(title)
      {
        action: 'query',
        format: 'json',
        titles: title,
        prop: 'imageinfo',
        iiprop: 'extmetadata'
      }
    end

    def read(data, title)
      pages = data.dig('query', 'pages')
      event = EVENTS[shape_of(pages)]
      return report(event) if event

      page = pages.values.first if pages.size == 1
      return report(EVENTS[:unexpected]) unless about?(page, title, data.dig('query', 'normalized'))

      rights_for(page)
    end

    def shape_of(pages)
      SHAPES.each do |name, predicate|
        return name if predicate.call(pages)
      end
      :ready
    end

    def report(event, **details)
      @reporter.report(event: event, provider: PROVIDER, **details)
      nil
    end

    # True when the page is named as requested, or when the reply's only name
    # mapping leads from the requested name to the page's. Names are never
    # rewritten locally, and any other mapping is treated as contradictory.
    def about?(page, requested, mappings)
      return false unless page.is_a?(Hash) && named_file?(page['title'])
      return page['title'] == requested if mappings.nil? || mappings == []

      only_mapping?(mappings, requested, page['title'])
    end

    def only_mapping?(mappings, from, to)
      mappings.is_a?(Array) && mappings.size == 1 && mappings.first.is_a?(Hash) &&
        mappings.first.values_at('from', 'to') == [from, to]
    end

    def named_file?(title)
      return false unless title.is_a?(String) && title.start_with?('File:')

      !title.delete_prefix('File:').match?(BLANK)
    end

    def rights_for(page)
      info = Array(page['imageinfo']).first
      meta = info['extmetadata'] if info.is_a?(Hash)
      pair(meta) if meta.is_a?(Hash)
    rescue StandardError
      report(EVENTS[:unexpected])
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
