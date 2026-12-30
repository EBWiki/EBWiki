# frozen_string_literal: true

require_relative 'commons_rights'
require_relative 'commons_source'
require_relative 'mugshot'
require_relative 'openverse_source'
require_relative 'person_name'
require_relative 'rights_path'
require_relative 'source_policy'
require_relative 'wikipedia_source'

module FriendlyPhotos
  class CandidateSearch
    WIKIMEDIA_UPLOAD_HOST = 'upload.wikimedia.org'

    def initialize(name:, http:, reporter:, city: nil, sleeper: Kernel.method(:sleep))
      @name = name.to_s.strip
      @person = PersonName.new(@name)
      @city = city.to_s.strip
      @http = http
      @reporter = reporter
      @sleeper = sleeper
    end

    # Returns the candidates. A block, when given, is called with the name of
    # each provider whose search failed, so the caller can tell a failed search
    # from one that found nothing.
    def call(&)
      # One word, or none, cannot say who a picture shows.
      return [] if @person.last.nil?

      prepare(collect(&))
    end

    private

    def collect(&)
      providers.flat_map { |provider| fetch(provider, &) }
    end

    def providers
      rights = CommonsRights.new(http: @http, reporter: @reporter)
      [
        WikipediaSource.new(http: @http, rights: rights, reporter: @reporter),
        CommonsSource.new(http: @http, sleeper: @sleeper),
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
      yield provider.class.provider_name if block_given?
      []
    end

    def query
      [@name, @city].reject(&:empty?).join(' ')
    end

    def prepare(hits)
      combined = hits.group_by { |hit| file_identity(hit.image_url) }
                     .filter_map { |_, group| combine(group) if names_person?(group) }
      portraits, flagged = combined.partition { |hit| !hit.likely_mugshot }
      portraits + flagged
    end

    # A provider's text search also returns pages that only mention the words
    # searched for, such as an election page or a team page. Keep a picture only
    # when the person's full name is in the title, page address or file name of
    # at least one copy of it. A name buried in a description is not enough.
    def names_person?(group)
      group.any? do |hit|
        [hit.title, hit.page_url, hit.image_url.to_s.split('/').last].any? do |text|
          @person.found_in?(decoded(text))
        end
      end
    end

    def decoded(text)
      URI.decode_www_form_component(text.to_s.tr('_', ' ')).scrub
    rescue ArgumentError
      text.to_s
    end

    # Wikipedia and Commons can return the same upload with different utm_*
    # tracking parameters. Drop those for Wikimedia uploads so the copies merge
    # and share one booking flag; other providers' URLs are left as they are.
    def file_identity(url)
      uri = URI.parse(url.to_s)
      return url unless uri.host == WIKIMEDIA_UPLOAD_HOST && uri.query

      params = URI.decode_www_form(uri.query).reject { |key, _| key.start_with?('utm_') }
      uri.query = params.empty? ? nil : URI.encode_www_form(params)
      uri.to_s
    rescue URI::InvalidURIError, ArgumentError
      url
    end

    def combine(group)
      return if group.any? { |hit| SourcePolicy.excluded_hit?(hit) }

      chosen = group.max_by { |hit| rights_rank(hit) }
      chosen.likely_mugshot = group.any? { |hit| hit.likely_mugshot || Mugshot.marked?(hit) }
      chosen
    end

    # A copy with both a license name and a rights link beats one with only
    # one of them, which beats one with neither.
    def rights_rank(hit)
      parts = [RightsPath.license_label(hit), RightsPath.sanitize_url(hit.license_url).to_s]
      parts.count { |part| !part.empty? }
    end
  end
end
