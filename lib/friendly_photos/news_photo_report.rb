# frozen_string_literal: true

require_relative 'ordered_workers'

module FriendlyPhotos
  # One row per person: the best news or memorial photo found in the pages
  # their cases link to. These photos belong to the news site or family that
  # published them, so every one needs permission or a fair-use call before
  # use. It reads only; nothing is saved to a case.
  class NewsPhotoReport
    STATUSES = %w[has_image found unsure flagged_only unreachable no_links not_found].freeze
    # An image that turns up for this many people is a site's default share
    # picture, not a photo of any one of them.
    SHARED_LIMIT = 3
    MAX_ALTERNATES = 2

    Row = Struct.new(:person, :status, :finding, :alternates, :tried, :reached, :failures,
                     :misses, keyword_init: true)

    # search: callable(person) -> NewsPhotoSearch::Result
    def initialize(search:, workers: 1, on_row: nil)
      @search = search
      @workers = [workers.to_i, 1].max
      @on_row = on_row
    end

    def call(people)
      results = OrderedWorkers.new(count: @workers, on_result: @on_row)
                              .map(people) { |person| [person, lookup(person)] }
      shared = shared_images(results)
      results.map { |person, result| row_for(person, result, shared) }
    end

    def self.counts(rows)
      tally = rows.map(&:status).tally
      STATUSES.to_h { |status| [status, tally.fetch(status, 0)] }
              .merge('scene_flagged' => rows.count { |row| row.finding&.grade&.scene },
                     'people' => rows.size)
    end

    # Why pages couldn't be read, across every row, most common first.
    def self.failure_reasons(rows)
      add_up(rows.map(&:failures))
    end

    # Why pages that were read gave no photo, across every row.
    def self.miss_reasons(rows)
      add_up(rows.map(&:misses))
    end

    def self.add_up(tallies)
      totals = Hash.new(0)
      tallies.each { |tally| tally.to_h.each { |reason, count| totals[reason] += count } }
      totals.sort_by { |reason, count| [-count, reason] }.to_h
    end
    private_class_method :add_up

    private

    def lookup(person)
      person.photo? ? nil : @search.call(person)
    end

    # Images that turn up for SHARED_LIMIT or more people.
    def shared_images(results)
      found = results.filter_map { |_, result| result&.findings }
      totals = found.flat_map { |findings| findings.map(&:image_url).uniq }.tally
      totals.select { |_, total| total >= SHARED_LIMIT }.keys.to_set
    end

    def row_for(person, result, shared)
      return row(person, 'has_image') if result.nil?

      empty = empty_status(result)
      return row(person, empty, result) if empty

      best, *others = rank(result.findings.reject { |finding| shared.include?(finding.image_url) })
      return row(person, 'not_found', result) if best.nil?

      row(person, status_for(best), result, best, others.select(&:clean?))
    end

    def empty_status(result)
      return 'no_links' if result.tried.zero?

      'unreachable' if result.reached.zero?
    end

    def row(person, status, result = nil, finding = nil, others = [])
      Row.new(person: person, status: status, finding: finding,
              alternates: others.first(MAX_ALTERNATES), tried: result&.tried.to_i,
              reached: result&.reached.to_i, failures: result&.failures.to_h,
              misses: result&.misses.to_h)
    end

    # Not a booking photo first, then the surer match, then a live page over
    # an archived copy, then the order the case lists its links in.
    def rank(findings)
      findings.sort_by do |finding|
        [finding.clean? ? 0 : 1, finding.grade.rank, finding.archive_url ? 1 : 0,
         finding.order]
      end
    end

    # A booking photo or a scene or camera still is only ever listed for a
    # reviewer to look at, never offered as the person's photo.
    def status_for(finding)
      return 'flagged_only' unless finding.clean?

      finding.grade.high? ? 'found' : 'unsure'
    end
  end
end
