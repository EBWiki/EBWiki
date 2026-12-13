# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # Hands a reply's status and headers to HttpClient#get's block at most
    # once, including for a rate-limited reply that never got that far.
    #
    # HttpClient passes `call` (as a block) to the request, which calls it
    # when the headers arrive. When the request ends any other way (a limit,
    # the deadline, or the caller being cancelled with Thread#raise or
    # Thread#kill), HttpClient's cleanup calls `settle`: if a 429 status line
    # was read but never handed over, the block gets it then, with the
    # Retry-After read so far, so its hold is not lost.
    class Handoff
      RATE_LIMITED = 429

      # An error after a 429's status line becomes RateLimitedReply, carrying
      # the status and any Retry-After already read; anything else is
      # returned as it is.
      def self.broken(error, seen, now)
        rate_limited = HttpClient::RateLimitedReply
        return error unless seen.status == RATE_LIMITED && !error.is_a?(rate_limited)

        rate_limited.new("rate-limited reply broke off (#{error.class})",
                         status: RATE_LIMITED, retry_after: seen.retry_after,
                         retry_after_age: seen.retry_after_age(now))
      end

      def initialize(block)
        @block = block
        @handed = false
      end

      # The callback and the flag run with interrupts deferred, and the flag
      # is set only once the callback has returned, so a cancellation can
      # never leave a reply marked as handed over without its hold.
      def call(code, headers, retry_after_age = nil)
        Thread.handle_interrupt(Object => :never) do
          @block&.call(code, headers, retry_after_age)
          @handed = true
        end
      end

      def to_proc
        method(:call).to_proc
      end

      def settle(seen, now)
        return if @handed || seen.status != RATE_LIMITED

        headers = seen.retry_after ? { 'retry-after' => [seen.retry_after] } : {}
        call(seen.status, headers, seen.retry_after_age(now))
      end
    end
  end
end
