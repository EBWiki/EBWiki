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
      pages = MediaWikiPages.from(data).select { |page| page_image(page) }
      rights = rights_for(pages)
      pages.map { |page| hit_for(page, rights) }
    end

    private

    def search_params(query)
      {
        action: 'query',
        format: 'json',
        generator: 'search',
        gsrsearch: query,
        gsrlimit: '5',
        prop: 'pageimages|info',
        piprop: PAGE_IMAGE_PROPS,
        inprop: 'url'
      }
    end

    def page_image(page)
      return unless page.is_a?(Hash)

      image = page.dig('original', 'source').to_s
      image unless image.strip.empty?
    end

    # One Commons request for every file Wikipedia hosts on Commons. A failure
    # leaves every result listed without rights, as a missing record does.
    def rights_for(pages)
      names = pages.filter_map { |page| page['pageimage'] if commons_hosted?(page) }
      return {} if names.empty?

      @rights.call_many(names)
    rescue StandardError => e
      @reporter.report(
        event: 'commons_rights_lookup_failed',
        error: e,
        provider: CommonsRights::PROVIDER
      )
      {}
    end

    def commons_hosted?(page)
      SourcePolicy.commons_file_url?(page_image(page))
    end

    def hit_for(page, rights)
      found = rights[CommonsRights.key(page['pageimage'])] if commons_hosted?(page)
      build_hit(page, page_image(page), found)
    end

    def build_hit(page, image, rights)
      Hit.new(
        source: PROVIDER, title: page['title'].to_s, image_url: image,
        page_url: page_url(page), license: license_label(rights),
        license_url: rights&.dig(:license_url), author: nil,
        description: page['title'].to_s, likely_mugshot: false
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
