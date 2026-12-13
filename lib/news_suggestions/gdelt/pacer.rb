# frozen_string_literal: true

module NewsSuggestions
  module Gdelt
    # Keeps requests at least `interval` seconds apart. GDELT's rate-limit
    # reply asks for no more than one request every 5 seconds.
    #
    # The clock and the sleeper are injectable so tests never wait.
    class Pacer
      DEFAULT_INTERVAL = 5.0

      def initialize(interval: DEFAULT_INTERVAL,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) },
                     sleeper: ->(seconds) { sleep(seconds) })
        @interval = interval.to_f
        @clock = clock
        @sleeper = sleeper
        @last_at = nil
      end

      # Waits until the interval since the previous call has passed, then
      # records this call's time.
      def wait
        if @last_at
          remaining = @interval - (@clock.call - @last_at)
          @sleeper.call(remaining) if remaining.positive?
        end
        @last_at = @clock.call
      end
    end
  end
end
