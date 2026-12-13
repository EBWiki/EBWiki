# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # Admits one GDELT request at a time. A request starts only when
    #
    # - the previous request has finished, so a rate-limit reply it got has
    #   already set its cooldown;
    # - at least `interval` seconds have passed since the previous request
    #   finished (GDELT's rate-limit reply asks for one request every 5
    #   seconds); and
    # - any cooldown set by a rate-limit reply has passed.
    #
    # Waiting happens on a condition variable, which releases the lock, so
    # `cooldown` and the end of a request are never blocked by a waiter.
    # GDELT counts requests per outgoing address, so every Source in a
    # process shares Pacer.shared unless it is given its own.
    #
    # A caller never waits longer than `max_wait` seconds for admission.
    # When a cooldown would hold it longer, `run` raises Pacer::Busy at once
    # with the seconds left, and the request is not sent. The cooldown itself
    # stays in place, so nothing retries early.
    #
    # Taking a slot and installing its cleanup cannot be split by
    # Thread#raise or Thread#kill, so a cancelled caller never leaves the
    # pacer busy. Waiting and the request itself stay interruptible.
    #
    # The clock and the waiter are injectable so tests never wait. The waiter
    # gets the condition variable, the lock and the seconds to wait.
    class Pacer
      # Raised by `run` when a cooldown has longer to go than `max_wait`.
      class Busy < StandardError
        attr_reader :seconds

        def initialize(seconds)
          @seconds = seconds
          super("rate-limit cooldown has #{seconds.ceil}s left")
        end
      end

      DEFAULT_INTERVAL = 5.0
      DEFAULT_MAX_WAIT = 60.0
      # The longest hold kept for one rate-limit reply. A longer Retry-After
      # (a misconfigured or hostile server) would otherwise stop every fetch
      # for the life of the process. Callers still see the server's value in
      # FetchResult#retry_after.
      MAX_COOLDOWN = 86_400.0
      SHARED_LOCK = Mutex.new
      WAIT = ->(ready, lock, seconds) { ready.wait(lock, seconds) }

      attr_reader :interval

      def self.shared
        SHARED_LOCK.synchronize { @shared ||= new }
      end

      def initialize(interval: DEFAULT_INTERVAL, max_wait: DEFAULT_MAX_WAIT,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                     waiter: WAIT)
        @interval = interval.to_f
        @max_wait = max_wait.to_f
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
      # whether it returned, raised or was interrupted. Raises Busy without
      # running the block when a cooldown has more than `max_wait` to go.
      def run(&)
        Thread.handle_interrupt(Object => :never) do
          admit
          begin
            Thread.handle_interrupt(Object => :immediate, &)
          ensure
            finish
          end
        end
      end

      # Holds every later request until `seconds` from now, counted from when
      # the rate-limit reply arrived. A shorter hold never shortens a longer
      # one already in place. A delay that is not a finite, non-negative
      # number is ignored, and one over MAX_COOLDOWN is held for one day.
      def cooldown(seconds)
        seconds = seconds.to_f
        return unless seconds.finite? && !seconds.negative?

        seconds = [seconds, MAX_COOLDOWN].min

        @lock.synchronize do
          @not_before = [@not_before, @clock.call + seconds].compact.max
          @ready.broadcast
        end
      end

      private

      # Runs with interrupts deferred; only the wait itself can be
      # interrupted, and the slot is taken only after it.
      def admit
        @lock.synchronize do
          await_slot
          @busy = true
        end
      end

      def await_slot
        now = @clock.call
        deadline = now + @max_wait
        loop do
          delay = ready_at - now
          break unless @busy || delay.positive?

          wait_for_turn(delay, deadline - now)
          now = @clock.call
          raise Busy, [ready_at - now, @interval].max if now > deadline
        end
      end

      def wait_for_turn(delay, remaining)
        raise Busy, delay if delay > remaining && delay.positive?
        raise Busy, @interval if remaining <= 0

        delay = remaining if @busy
        Thread.handle_interrupt(Object => :immediate) { @waiter.call(@ready, @lock, delay) }
      end

      def finish
        @lock.synchronize do
          @busy = false
          @ready.broadcast
          @last_at = @clock.call
        end
      end

      def ready_at
        [@last_at && (@last_at + @interval), @not_before].compact.max || -Float::INFINITY
      end
    end
  end
end
