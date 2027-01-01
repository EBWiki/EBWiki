# frozen_string_literal: true

require_relative 'request_error'

module FriendlyPhotos
  # Runs a request again, after a short wait, when the server said it was too
  # busy. Any other failure, and a busy reply to the last try, is raised.
  module BusyRetry
    # Seconds to wait before the second and third try. Kept short because the
    # case photo page waits for the search.
    DELAYS = [1, 3].freeze
    BUSY = %w[
      http_429 http_502 http_503 http_504
      mediawiki_cirrussearch-too-busy-error mediawiki_maxlag mediawiki_ratelimited
    ].freeze

    def self.call(sleeper:)
      waits = DELAYS.dup
      begin
        yield
      rescue RequestError => e
        raise unless waits.any? && BUSY.include?(e.message)

        sleeper.call(waits.shift)
        retry
      end
    end
  end
end
