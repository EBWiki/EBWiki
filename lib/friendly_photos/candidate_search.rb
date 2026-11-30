# frozen_string_literal: true

require_relative 'commons_rights'
require_relative 'commons_source'
require_relative 'mugshot'
require_relative 'openverse_source'
require_relative 'source_policy'
require_relative 'wikipedia_source'

module FriendlyPhotos
  class CandidateSearch
    def initialize(name:, http:, reporter:, city: nil)
      @name = name.to_s.strip
      @city = city.to_s.strip
      @http = http
      @reporter = reporter
    end

    def call
      return [] if @name.empty?

      prepare(collect)
    end

    private

    def collect
      providers.flat_map { |provider| fetch(provider) }
    end

    def providers
      rights = CommonsRights.new(http: @http, reporter: @reporter)
      [
        WikipediaSource.new(http: @http, rights: rights, reporter: @reporter),
        CommonsSource.new(http: @http),
        OpenverseSource.new(http: @http)
      ]
    end

    def fetch(provider)
      provider.call(query: query)
    rescue StandardError => e
      @reporter.report(
        event: 'friendly_photos_source_search_failed',
        error: e,
        provider: provider.class.provider_name
      )
      []
    end

    def query
      [@name, @city].reject(&:empty?).join(' ')
    end

    def prepare(hits)
      hits.uniq(&:image_url)
          .reject { |hit| SourcePolicy.excluded_hit?(hit) }
          .map { |hit| mark_mugshot(hit) }
    end

    def mark_mugshot(hit)
      hit.likely_mugshot = Mugshot.marked?(hit)
      hit
    end
  end
end
