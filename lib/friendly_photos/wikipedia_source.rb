# frozen_string_literal: true

require 'uri'
require_relative 'commons_rights'
require_relative 'hit'
require_relative 'media_wiki_pages'
require_relative 'rights_path'
require_relative 'source_policy'

module FriendlyPhotos
  class WikipediaSource
    API = 'https://en.wikipedia.org/w/api.php'
    PROVIDER = 'wikipedia'
    PAGE_IMAGE_PROPS = 'original|name'
    PAGE_IMAGE_LICENSE = RightsPath::UNRESOLVED_LABEL
    SEARCH_PARAMS = {
      action: 'query',
      format: 'json',
      generator: 'search',
      gsrlimit: '5',
      prop: 'pageimages|info|extracts',
      piprop: PAGE_IMAGE_PROPS,
      inprop: 'url',
      # The plain text introduction of each page, to check place and year.
      exintro: '1',
      explaintext: '1',
      exlimit: 'max'
    }.freeze

    def self.provider_name
      PROVIDER
    end

    def initialize(http:, rights:, reporter:)
      @http = http
      @rights = rights
      @reporter = reporter
    end

    def call(query:)
      data = @http.get_json(API, search_params(query))
      MediaWikiPages.from(data).filter_map { |page| hit_for(page) }
    end

    private

    def search_params(query)
      SEARCH_PARAMS.merge(gsrsearch: query)
    end

    def hit_for(page)
      return unless page.is_a?(Hash)

      image = page.dig('original', 'source').to_s
      return if image.strip.empty?

      rights = rights_for(page['pageimage'], image)
      build_hit(page, image, rights)
    end

    def rights_for(filename, image)
      return unless SourcePolicy.commons_file_url?(image)

      @rights.call(filename)
    rescue StandardError => e
      @reporter.report(
        event: 'commons_rights_lookup_failed',
        error: e,
        provider: CommonsRights::PROVIDER
      )
      nil
    end

    def build_hit(page, image, rights)
      Hit.new(
        source: PROVIDER, title: page['title'].to_s, image_url: image,
        page_url: page_url(page), license: license_label(rights),
        license_url: rights&.dig(:license_url), author: nil,
        description: page['title'].to_s, likely_mugshot: false,
        page_text: page['extract'].to_s
      )
    end

    def license_label(rights)
      label = rights&.dig(:license).to_s.strip
      return label unless label.empty?

      PAGE_IMAGE_LICENSE
    end

    def page_url(page)
      full = page['fullurl'].to_s.strip
      return full unless full.empty?

      title = URI.encode_www_form_component(page['title'].to_s)
      "https://en.wikipedia.org/wiki/#{title}"
    end
  end
end
