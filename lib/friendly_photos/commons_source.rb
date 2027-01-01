# frozen_string_literal: true

require 'uri'
require_relative 'busy_retry'
require_relative 'hit'
require_relative 'media_wiki_pages'
require_relative 'plain_text'

module FriendlyPhotos
  class CommonsSource
    API = 'https://commons.wikimedia.org/w/api.php'
    PROVIDER = 'wikimedia_commons'
    IMAGE_TYPES = %w[image/jpeg image/png image/gif image/webp].freeze
    # Widest preview the finder asks Wikimedia for. Wikimedia only scales
    # down, so a smaller original comes back at its own size.
    PREVIEW_WIDTH = 640
    SEARCH_PARAMS = {
      action: 'query',
      format: 'json',
      generator: 'search',
      gsrnamespace: '6',
      gsrlimit: '8',
      prop: 'imageinfo',
      iiprop: 'url|mime|extmetadata',
      iiurlwidth: PREVIEW_WIDTH.to_s
    }.freeze

    def self.provider_name
      PROVIDER
    end

    def initialize(http:, sleeper: Kernel.method(:sleep))
      @http = http
      @sleeper = sleeper
    end

    def call(query:)
      pages(query).filter_map { |page| hit_for(page) }
    end

    private

    def pages(query)
      BusyRetry.call(sleeper: @sleeper) do
        MediaWikiPages.from(@http.get_json(API, search_params(query)))
      end
    end

    def search_params(query)
      SEARCH_PARAMS.merge(gsrsearch: query)
    end

    def hit_for(page)
      return unless page.is_a?(Hash)

      info = Array(page['imageinfo']).first
      return unless info.is_a?(Hash) && info['url']
      return unless IMAGE_TYPES.include?(info['mime'].to_s)

      build_hit(page, info)
    end

    def build_hit(page, info)
      meta = info['extmetadata'] || {}
      Hit.new(
        source: PROVIDER, title: PlainText.strip(page['title']), image_url: info['url'],
        preview_url: preview_url(info), page_url: page_url(page, info),
        license: PlainText.strip(meta.dig('LicenseShortName', 'value')),
        license_url: meta.dig('LicenseUrl', 'value').to_s.strip,
        author: PlainText.strip(meta.dig('Artist', 'value')),
        description: PlainText.strip(meta.dig('ImageDescription', 'value')),
        likely_mugshot: false
      )
    end

    def preview_url(info)
      thumb = info['thumburl'].to_s.strip
      thumb unless thumb.empty?
    end

    def page_url(page, info)
      full = info['descriptionurl'].to_s.strip
      return full unless full.empty?

      title = URI.encode_www_form_component(page['title'].to_s)
      "https://commons.wikimedia.org/wiki/#{title}"
    end
  end
end
