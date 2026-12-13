# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # Keeps requests at least `interval` seconds apart, and holds them back
    # for as long as the server asked after a rate-limit reply. GDELT's
    # rate-limit reply asks for no more than one request every 5 seconds.
    #
    # `wait` is synchronized, so threads sharing a pacer are admitted one at
    # a time. GDELT counts requests per outgoing address, so every Source in
    # a process shares Pacer.shared unless it is given its own.
    #
    # The clock and the sleeper are injectable so tests never wait.
    class Pacer
      DEFAULT_INTERVAL = 5.0
      SHARED_LOCK = Mutex.new

      def self.shared
        SHARED_LOCK.synchronize { @shared ||= new }
      end

      def initialize(interval: DEFAULT_INTERVAL,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                     sleeper: ->(seconds) { sleep(seconds) })
        @interval = interval.to_f
        @clock = clock
        @sleeper = sleeper
        @lock = Mutex.new
        @last_at = nil
        @not_before = nil
      end

      # Waits until both the interval since the previous request and any
      # cooldown have passed, then records this request's time.
      def wait
        @lock.synchronize do
          remaining = ready_at - @clock.call
          @sleeper.call(remaining) if remaining.positive?
          @last_at = @clock.call
        end
      end

      # Holds every later request until `seconds` from now, counted from when
      # the rate-limit reply arrived. A shorter hold never shortens a longer
      # one already in place.
      def cooldown(seconds)
        @lock.synchronize do
          until_time = @clock.call + seconds.to_f
          @not_before = [@not_before, until_time].compact.max
        end
      end

      private

      def ready_at
        [@last_at && (@last_at + @interval), @not_before].compact.max || -Float::INFINITY
      end
    end
  end
end
