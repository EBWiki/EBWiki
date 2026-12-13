# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # Admits one GDELT request at a time. A request starts only when
    #
    # - the previous request has finished, so a rate-limit reply it got has
    #   already set its cooldown;
    # - at least `interval` seconds have passed since the previous request
    #   started (GDELT's rate-limit reply asks for one request every 5
    #   seconds); and
    # - any cooldown set by a rate-limit reply has passed.
    #
    # Waiting happens on a condition variable, which releases the lock, so
    # `cooldown` and the end of a request are never blocked by a waiter.
    # GDELT counts requests per outgoing address, so every Source in a
    # process shares Pacer.shared unless it is given its own.
    #
    # The clock and the waiter are injectable so tests never wait. The waiter
    # gets the condition variable, the lock and the seconds to wait (nil means
    # until signalled).
    class Pacer
      DEFAULT_INTERVAL = 5.0
      SHARED_LOCK = Mutex.new
      WAIT = ->(ready, lock, seconds) { ready.wait(lock, seconds) }

      def self.shared
        SHARED_LOCK.synchronize { @shared ||= new }
      end

      def initialize(interval: DEFAULT_INTERVAL,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                     waiter: WAIT)
        @interval = interval.to_f
        @clock = clock
        @waiter = waiter
        @lock = Mutex.new
        @ready = ConditionVariable.new
        @busy = false
        @last_at = nil
        @not_before = nil
      end

      # Waits for this request's turn, runs the block (the request) and
      # returns its value. The next request is admitted when the block ends,
      # whether it returned or raised.
      def run
        admit
        begin
          yield
        ensure
          finish
        end
      end

      # Holds every later request until `seconds` from now, counted from when
      # the rate-limit reply arrived. A shorter hold never shortens a longer
      # one already in place. A delay that is not a finite, non-negative
      # number is ignored.
      def cooldown(seconds)
        seconds = seconds.to_f
        return unless seconds.finite? && !seconds.negative?

        @lock.synchronize do
          @not_before = [@not_before, @clock.call + seconds].compact.max
          @ready.broadcast
        end
      end

      private

      def admit
        @lock.synchronize do
          loop do
            delay = @busy ? nil : ready_at - @clock.call
            break if delay && !delay.positive?

            @waiter.call(@ready, @lock, delay)
          end
          @busy = true
          @last_at = @clock.call
        end
      end

      def finish
        @lock.synchronize do
          @busy = false
          @ready.broadcast
        end
      end

      def ready_at
        [@last_at && (@last_at + @interval), @not_before].compact.max || -Float::INFINITY
      end
    end
  end
end
