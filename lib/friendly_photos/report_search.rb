# frozen_string_literal: true

require_relative 'candidate_search'

module FriendlyPhotos
  # Runs the photo finder's search for one person and counts provider
  # failures, so the report can tell "nothing found" from "search failed".
  class ReportSearch
    PROVIDER_COUNT = 3

    class CountingReporter
      attr_reader :failures

      def initialize(reporter)
        @reporter = reporter
        @failures = 0
      end

      def report(event:, error: nil, **context)
        @failures += 1 if event.to_s == 'friendly_photos_source_search_failed'
        @reporter.report(event: event, error: error, **context)
      end
    end

    def initialize(http:, reporter:, search_class: CandidateSearch)
      @http = http
      @reporter = reporter
      @search_class = search_class
    end

    def call(person)
      counting = CountingReporter.new(@reporter)
      hits = @search_class.new(name: person.name.display, city: person.city, http: @http,
                               reporter: counting).call
      [hits, counting.failures, PROVIDER_COUNT]
    end
  end
end
