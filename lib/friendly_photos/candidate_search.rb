# frozen_string_literal: true

require_relative 'case_match'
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

    # facts may hold the case's city, state and year. The city is also part of
    # the search words. All three are used to check what comes back.
    def initialize(name:, http:, reporter:, sleeper: Kernel.method(:sleep), **facts)
      @name = name.to_s.strip
      @person = PersonName.new(@name)
      @city = facts[:city].to_s.strip
      @case_match = CaseMatch.new(person: @person, **facts)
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
      cap_openverse(matches_first(portraits) + matches_first(flagged))
    end

    # So that a list cut short keeps the results that match the case.
    def matches_first(hits)
      hits.partition(&:case_match).flatten(1)
    end

    # Applied after the name check, so unrelated results do not use up the
    # places meant for pictures of the person.
    def cap_openverse(hits)
      kept = 0
      hits.select do |hit|
        hit.source != OpenverseSource::PROVIDER || (kept += 1) <= OpenverseSource::MAX_HITS
      end
    end

    # A provider's text search also returns pages that only mention the words
    # searched for, such as an election page or a team page. Keep a picture only
    # when the person's full name is in the title, the last part of the page
    # address or the file name of at least one copy of it. A name buried in a
    # description, or a folder such as a photographer's account, is not enough.
    def names_person?(group)
      group.any? do |hit|
        [hit.title, last_part(hit.page_url), last_part(hit.image_url)].any? do |text|
          @person.found_in?(decoded(text))
        end
      end
    end

    # A query or fragment can carry words, such as a campaign name, that say
    # nothing about the picture.
    def last_part(url)
      url.to_s.sub(/[?#].*\z/m, '').split('/').last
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
      # One copy has to give all of it. Words are not pieced together across copies.
      chosen.case_match = group.any? { |hit| @case_match.match?(hit) }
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
