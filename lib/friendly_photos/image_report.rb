# frozen_string_literal: true

require_relative 'attribution'
require_relative 'image_rights'
require_relative 'match_confidence'
require_relative 'rights_path'

module FriendlyPhotos
  # Builds one report row per person: the photo the case page already shows,
  # or the best photo the search found, how sure the match is, and its rights.
  # It reads only; choosing and saving a photo stays a person's job.
  class ImageReport
    STATUSES = %w[has_image found_free found_not_free unsure flagged_only not_found search_error].freeze
    MAX_ALTERNATES = 2

    Row = Struct.new(
      :person, :status, :hit, :grade, :rights, :alternates, :failures,
      keyword_init: true
    )

    # search: callable(person) -> [hits, failure_count, provider_count]
    # context: callable(page_url) -> text or nil, for the match check
    def initialize(search:, context: ->(_url) {}, workers: 1, on_row: nil)
      @search = search
      @context = context
      @workers = [workers.to_i, 1].max
      @on_row = on_row
    end

    def call(people)
      queue = Queue.new
      people.each_with_index { |person, index| queue << [person, index] }
      rows = Array.new(queue.size)
      lock = Mutex.new
      Array.new(@workers) do
        Thread.new do
          loop do
            person, index = queue.pop(true)
            row = row_for(person)
            lock.synchronize do
              rows[index] = row
              @on_row&.call(row)
            end
          rescue ThreadError
            break
          end
        end
      end.each(&:join)
      rows
    end

    def self.counts(rows)
      tally = rows.map(&:status).tally
      STATUSES.to_h { |status| [status, tally.fetch(status, 0)] }.merge('people' => rows.size)
    end

    private

    def row_for(person)
      return Row.new(person: person, status: 'has_image', alternates: [], failures: 0) if person.photo?

      hits, failures, providers = @search.call(person)
      graded = grade_all(person, hits)
      choose(person, graded, failures: failures, all_failed: hits.empty? && failures.positive? && failures >= providers)
    end

    def grade_all(person, hits)
      confidence = MatchConfidence.new(person)
      hits.map do |hit|
        grade = confidence.grade(hit)
        grade = confidence.grade(hit, context: @context.call(hit.page_url)) if grade.level == 'medium'
        [hit, grade]
      end
    end

    def choose(person, graded, failures:, all_failed:)
      return Row.new(person: person, status: 'search_error', alternates: [], failures: failures) if all_failed

      matches = graded.reject { |_, grade| grade.level == 'low' }
      return Row.new(person: person, status: 'not_found', alternates: [], failures: failures) if matches.empty?

      ranked = matches.sort_by { |hit, grade| [hit.likely_mugshot ? 1 : 0, -grade.rank, rights_rank(hit)] }
      hit, grade = ranked.first
      Row.new(
        person: person, status: status_for(hit, grade), hit: hit, grade: grade,
        rights: ImageRights.status(hit), failures: failures,
        alternates: ranked.drop(1).reject { |other, _| other.likely_mugshot }.first(MAX_ALTERNATES).map(&:first)
      )
    end

    def status_for(hit, grade)
      return 'flagged_only' if hit.likely_mugshot
      return 'unsure' unless grade.high?

      ImageRights.status(hit) == 'free' ? 'found_free' : 'found_not_free'
    end

    def rights_rank(hit)
      { 'free' => 0, 'unknown' => 1, 'not_free' => 2 }.fetch(ImageRights.status(hit))
    end
  end
end
