# frozen_string_literal: true

require_relative 'attribution'
require_relative 'image_rights'
require_relative 'match_confidence'
require_relative 'ordered_workers'
require_relative 'rights_path'

module FriendlyPhotos
  # Builds one report row per person: the photo the case page already shows,
  # or the best photo the search found, how sure the match is, and its rights.
  # It reads only; choosing and saving a photo stays a person's job.
  class ImageReport
    STATUSES = %w[has_image found_free found_not_free unsure flagged_only not_found
                  search_error].freeze
    MAX_ALTERNATES = 2

    Row = Struct.new(
      :person, :status, :hit, :grade, :rights, :alternates, :failures,
      keyword_init: true
    )

    # search: callable(person) -> [hits, failure_count, provider_count]
    # context: callable(page_url) -> text or nil, for the match check
    # non_commercial_ok: true for a non-commercial site, so CC BY-NC counts as free
    def initialize(search:, context: ->(_url) {}, workers: 1, on_row: nil, non_commercial_ok: false)
      @search = search
      @non_commercial_ok = non_commercial_ok
      @context = context
      @workers = [workers.to_i, 1].max
      @on_row = on_row
    end

    def call(people)
      workers = OrderedWorkers.new(count: @workers, on_result: @on_row)
      workers.map(people) { |person| row_for(person) }
    end

    def self.counts(rows)
      tally = rows.map(&:status).tally
      STATUSES.to_h { |status| [status, tally.fetch(status, 0)] }.merge('people' => rows.size)
    end

    private

    def row_for(person)
      return empty_row(person, 'has_image', 0) if person.photo?

      hits, failures, providers = @search.call(person)
      return empty_row(person, 'search_error', failures) if all_failed?(hits, failures, providers)

      matches = grade_all(person, hits).reject { |_, grade| grade.level == 'low' }
      return empty_row(person, 'not_found', failures) if matches.empty?

      best_row(person, rank(matches), failures)
    end

    def all_failed?(hits, failures, providers)
      hits.empty? && failures.positive? && failures >= providers
    end

    def empty_row(person, status, failures)
      Row.new(person: person, status: status, alternates: [], failures: failures)
    end

    def grade_all(person, hits)
      confidence = MatchConfidence.new(person)
      hits.map do |hit|
        grade = confidence.grade(hit)
        next [hit, grade] unless grade.level == 'medium'

        [hit, confidence.grade(hit, context: @context.call(hit.page_url))]
      end
    end

    # Not a booking photo first, then the surer match, then the freer license.
    def rank(matches)
      matches.sort_by { |hit, grade| [hit.likely_mugshot ? 1 : 0, -grade.rank, rights_rank(hit)] }
    end

    def best_row(person, ranked, failures)
      hit, grade = ranked.first
      Row.new(
        person: person, status: status_for(hit, grade), hit: hit, grade: grade,
        rights: rights_of(hit), failures: failures, alternates: alternates(ranked)
      )
    end

    def alternates(ranked)
      ranked.drop(1).map(&:first).reject(&:likely_mugshot).first(MAX_ALTERNATES)
    end

    def status_for(hit, grade)
      return 'flagged_only' if hit.likely_mugshot
      return 'unsure' unless grade.high?

      rights_of(hit) == 'free' ? 'found_free' : 'found_not_free'
    end

    def rights_rank(hit)
      { 'free' => 0, 'unknown' => 1, 'not_free' => 2 }.fetch(rights_of(hit))
    end

    def rights_of(hit)
      ImageRights.status(hit, non_commercial_ok: @non_commercial_ok)
    end
  end
end
