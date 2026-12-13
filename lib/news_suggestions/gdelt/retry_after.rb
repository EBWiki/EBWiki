# frozen_string_literal: true

require 'time'

module NewsSuggestions
  module Gdelt
    # Reads a Retry-After header value as a number of seconds to wait.
    #
    # Accepts whole or decimal seconds ("30", "010", "2.5") and HTTP dates
    # ("Sun, 13 Dec 2026 12:00:30 GMT"). A date in the past means 0. Returns
    # nil when the value is missing, unreadable or too large to be a finite
    # number of seconds, so the caller picks its own default.
    module RetryAfter
      SECONDS = /\A\d+(?:\.\d+)?\z/

      module_function

      def seconds(value, now: Time.now.utc)
        text = value.to_s.strip
        return nil if text.empty?
        return finite(text.to_f) if text.match?(SECONDS)

        [Time.httpdate(text) - now, 0.0].max
      rescue ArgumentError
        nil
      end

      def finite(seconds)
        seconds if seconds.finite?
      end

      # The first Retry-After value among headers whose names may be in any
      # letter case and whose values may be strings or arrays of strings.
      def from_headers(headers, now: Time.now.utc)
        seconds(first_value(headers), now: now)
      end

      # Whether that value is a count of seconds rather than an HTTP date.
      def in_seconds?(headers)
        first_value(headers).to_s.strip.match?(SECONDS)
      end

      def first_value(headers)
        _, value = headers.to_h.find { |name, _| name.to_s.casecmp?('retry-after') }
        Array(value).first
      end
    end
  end
end
