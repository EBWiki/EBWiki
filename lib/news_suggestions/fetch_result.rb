# frozen_string_literal: true

module NewsSuggestions
  # What a news source returned for one search phrase.
  #
  # status is :ok (candidates may be empty), :throttled (try again after
  # retry_after seconds) or :failed (error says why). Only :ok means the
  # source actually answered, so only :ok can mean "nothing found".
  FetchResult = Data.define(:query, :status, :candidates, :retry_after, :error) do
    def self.ok(query, candidates)
      new(query: query, status: :ok, candidates: candidates, retry_after: nil, error: nil)
    end

    def self.throttled(query, retry_after)
      new(query: query, status: :throttled, candidates: [], retry_after: retry_after, error: nil)
    end

    def self.failed(query, error)
      new(query: query, status: :failed, candidates: [], retry_after: nil, error: error)
    end

    def ok?
      status == :ok
    end
  end
end
