# frozen_string_literal: true

require_relative 'hit'
require_relative 'plain_text'
require_relative 'source_policy'

module FriendlyPhotos
  class OpenverseSource
    API = 'https://api.openverse.org/v1/images/'
    PROVIDER = 'openverse'
    # Openverse also returns images from hosts the finder can't show or attach,
    # so ask for a full anonymous page and keep the first usable ones.
    PAGE_SIZE = '20'
    MAX_HITS = 6

    def self.provider_name
      PROVIDER
    end

    def initialize(http:)
      @http = http
    end

    def call(query:)
      data = @http.get_json(API, { q: query, page_size: PAGE_SIZE, license_type: 'all' })
      Array(data['results']).lazy.filter_map { |result| hit_for(result) }.first(MAX_HITS)
    end

    private

    def hit_for(result)
      return unless result.is_a?(Hash)

      image = result['url'].to_s
      return unless SourcePolicy.allowed_image_url?(image)

      build_hit(result, image)
    end

    def build_hit(result, image)
      Hit.new(
        source: PROVIDER, title: PlainText.strip(result['title']), image_url: image,
        page_url: page_url(result, image),
        license: PlainText.strip(result['license']),
        license_url: result['license_url'].to_s.strip,
        author: PlainText.strip(result['creator']),
        description: PlainText.strip(result['title']),
        likely_mugshot: false
      )
    end

    def page_url(result, image)
      landing = result['foreign_landing_url'].to_s.strip
      return landing unless landing.empty?

      image
    end
  end
end
