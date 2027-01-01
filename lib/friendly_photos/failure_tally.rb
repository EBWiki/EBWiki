# frozen_string_literal: true

module FriendlyPhotos
  # Wraps an error reporter and counts search failures by provider and reason,
  # so a report run can say why searches failed, not only how many did.
  # Safe to share across worker threads.
  class FailureTally
    FAILURE_EVENT = 'friendly_photos_source_search_failed'

    def initialize(reporter)
      @reporter = reporter
      @counts = Hash.new(0)
      @lock = Mutex.new
    end

    def report(event:, error: nil, **context)
      count(context[:provider], error) if event.to_s == FAILURE_EVENT
      @reporter.report(event: event, error: error, **context)
    end

    # { "wikipedia http_429" => 12, ... }, most common first.
    def to_h
      @lock.synchronize { @counts.sort_by { |key, total| [-total, key] }.to_h }
    end

    private

    def count(provider, error)
      key = "#{provider || 'unknown'} #{reason(error)}"
      @lock.synchronize { @counts[key] += 1 }
    end

    def reason(error)
      return 'unknown' if error.nil?
      return error.message.to_s[0, 40] if error.is_a?(RequestError)

      error.class.name
    end
  end
end
