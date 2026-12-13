# frozen_string_literal: true

require 'uri'

module NewsSuggestions
  module Gdelt
    # The address of one GDELT DOC 2.0 article-list search.
    #
    # GDELT's article search covers only about the last 3 months, returns at
    # most 250 records, and sorts by relevance unless told otherwise. Newest
    # first suits watching a case for new coverage.
    class Request
      ENDPOINT = 'https://api.gdeltproject.org/api/v2/doc/doc'
      MAX_RECORDS = 250
      DEFAULT_RECORDS = 25
      DEFAULT_TIMESPAN = '3months'

      def initialize(max_records: DEFAULT_RECORDS, timespan: DEFAULT_TIMESPAN)
        @max_records = max_records.to_i.clamp(1, MAX_RECORDS)
        @timespan = timespan.to_s
      end

      def url(query)
        phrase = query.to_s.squish
        raise ArgumentError, 'query is blank' if phrase.empty?

        params = { query: phrase, mode: 'artlist', format: 'json', sort: 'DateDesc',
                   maxrecords: @max_records, timespan: @timespan }
        "#{ENDPOINT}?#{URI.encode_www_form(params)}"
      end
    end
  end
end
