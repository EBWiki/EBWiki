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

      def initialize(block)
        @block = block
        @handed = false
      end

      def call(code, headers, retry_after_age = nil)
        @handed = true
        @block&.call(code, headers, retry_after_age)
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
