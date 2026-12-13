# frozen_string_literal: true

module NewsSuggestions
  # Runs a case's search phrases through a news source and collects the
  # candidates for the Ranker.
  #
  # A source is any object whose `call(query)` returns a FetchResult;
  # Gdelt::Source is the first. Candidates found by more than one phrase are
  # kept once. The Report says which phrases were throttled or failed, so a
  # caller can tell "nothing found" apart from "could not ask".
  class Fetcher
    Report = Data.define(:candidates, :results) do
      def complete?
        results.all?(&:ok?)
      end

      def throttled
        results.select { |result| result.status == :throttled }
      end

      def failed
        results.select { |result| result.status == :failed }
      end
    end

    def initialize(source:, query_builder: QueryBuilder.new)
      @source = source
      @query_builder = query_builder
    end

    def call(profile)
      results = @query_builder.call(profile).map { |query| @source.call(query) }
      candidates = results.flat_map(&:candidates).uniq(&:url_key)
      Report.new(candidates: candidates, results: results)
    end
  end
end
