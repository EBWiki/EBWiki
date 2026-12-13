# frozen_string_literal: true

require 'uri'

module FriendlyPhotos
  # Fetches the opening paragraph of an English Wikipedia article, so a photo
  # found on "Killing of Jane Doe" can be checked against the date and place
  # the article gives. Other pages return nil. Answers are cached by page.
  class PageContext
    API = 'https://en.wikipedia.org/w/api.php'
    HOST = 'en.wikipedia.org'
    PREFIX = '/wiki/'

    def initialize(http:, reporter:)
      @http = http
      @reporter = reporter
      @cache = {}
      @lock = Mutex.new
    end

    def call(page_url)
      title = wikipedia_title(page_url)
      return if title.nil?

      cached = @lock.synchronize { @cache.fetch(title, :missing) }
      return cached unless cached == :missing

      text = fetch(title)
      @lock.synchronize { @cache[title] = text }
    end

    private

    def wikipedia_title(page_url)
      uri = URI.parse(page_url.to_s)
      return unless uri.host == HOST && uri.path.to_s.start_with?(PREFIX)

      URI.decode_www_form_component(uri.path.delete_prefix(PREFIX)).tr('_', ' ')
    rescue URI::InvalidURIError, ArgumentError
      nil
    end

    def fetch(title)
      data = @http.get_json(API, action: 'query', format: 'json', prop: 'extracts', exintro: '1',
                                 explaintext: '1', redirects: '1', titles: title)
      extracts(data.dig('query', 'pages'))
    rescue StandardError => e
      @reporter.report(event: 'friendly_photos_page_context_failed', error: e,
                       provider: 'wikipedia')
      nil
    end

    def extracts(pages)
      return unless pages.is_a?(Hash)

      pages.values.filter_map { |page| page['extract'] if page.is_a?(Hash) }.join(' ')
    end
  end
end
