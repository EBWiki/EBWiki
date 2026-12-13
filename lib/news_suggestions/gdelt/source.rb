# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'timeout'
require 'zlib'

module NewsSuggestions
  module Gdelt
    # Searches GDELT for one phrase and returns a FetchResult.
    #
    # A 200 reply is parsed into Candidates (an empty list when GDELT found
    # nothing). A 429 reply is "throttled": GDELT sends it as plain text, so it
    # is never parsed and never read as zero results, and the pacer holds
    # every later request for the wait the server asked for. Any other reply,
    # a body that is not a reply shape GDELT sends, a body that is too large,
    # too slow or badly compressed, or a network failure is "failed". Nothing
    # is raised for those, so one bad phrase does not stop the others.
    class Source
      # Failures of one request that must not stop the other phrases,
      # including a corrupt compressed body (Zlib::Error) and HttpClient's
      # size and deadline limits.
      # Net::HTTPExceptions covers a proxy that refuses the HTTPS tunnel, and
      # Net::HTTPHeaderSyntaxError a malformed response header.
      FETCH_ERRORS = [IOError, SocketError, SystemCallError, Timeout::Error,
                      OpenSSL::SSL::SSLError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError,
                      Net::ProtocolError, Net::HTTPExceptions, URI::InvalidURIError, Zlib::Error,
                      HttpClient::LimitError].freeze

      # Floats count whole milliseconds exactly up to 2**53.
      MAX_EXACT_MILLISECONDS = 2**53

      # A cooldown this source set, and when (monotonic clock).
      Hold = Data.define(:seconds, :at)

      # Wall time reads HTTP-date Retry-After values; monotonic time measures
      # how much of a hold is left. Both are injectable for tests.
      Clock = Data.define(:now, :monotonic) do
        def self.system
          new(now: -> { Time.now.utc },
              monotonic: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        end
      end

      def initialize(http: HttpClient.new, request: Request.new, parser: Parser.new,
                     pacer: Pacer.shared, clock: Clock.system)
        @http = http
        @request = request
        @parser = parser
        @pacer = pacer
        @clock = clock
      end

      # The request and its reply handling run inside the pacer's turn, so a
      # 429's cooldown is in place before any other request starts. While a
      # long cooldown is still running, the phrase comes back throttled at
      # once, without a request.
      #
      # A 429's cooldown is set as soon as its headers arrive, before its body
      # is read, so the phrase still comes back throttled, with the hold in
      # place, if the body then fails.
      def call(query)
        return FetchResult.failed(query, 'blank query') if query.to_s.squish.empty?

        url = @request.url(query)
        @pacer.run { fetch(query, url) }
      rescue Pacer::Busy => e
        FetchResult.throttled(query, e.seconds)
      end

      private

      def fetch(query, url)
        held = nil
        response = @http.get(url) do |code, headers|
          # The hold must be assigned before a deferred deadline can fire.
          Thread.handle_interrupt(HttpClient::DeadlineExceeded => :never) do
            held = hold(headers) if code == 429
          end
        end
        result_for(query, response, held)
      rescue *FETCH_ERRORS => e
        failure(query, e, held)
      end

      # A request that broke after a 429 was seen still comes back throttled,
      # with its hold in place; anything else is a failed phrase.
      def failure(query, error, held)
        held ||= hold(retry_after_headers(error), age: header_age(error)) if rate_limited?(error)
        return FetchResult.throttled(query, remaining(held)) if held

        FetchResult.failed(query, error.class.name)
      end

      # A 429 that broke off before its headers could be handed over. The
      # Retry-After read by then, if any, sets the hold; otherwise the default
      # hold applies.
      def rate_limited?(error)
        error.is_a?(HttpClient::LimitError) && error.status == 429
      end

      def retry_after_headers(error)
        error.retry_after ? { 'retry-after' => [error.retry_after] } : {}
      end

      # How long ago a Retry-After in seconds arrived, so a stall after it is
      # not added to the wait. An HTTP date is already read against the
      # current time, so it needs no correction.
      def header_age(error)
        return 0.0 unless error.retry_after.to_s.strip.match?(RetryAfter::SECONDS)

        [error.retry_after_age.to_f, 0.0].max
      end

      def result_for(query, response, held)
        case response.code
        when 200 then FetchResult.ok(query, @parser.call(response.body))
        when 429 then FetchResult.throttled(query, remaining(held || hold(response.headers)))
        else FetchResult.failed(query, "HTTP #{response.code}")
        end
      rescue Parser::Error => e
        FetchResult.failed(query, e.message)
      end

      # Sets the cooldown and returns it with the time it started: `age`
      # seconds ago when the Retry-After arrived that long before. Holds at
      # least the pacer's interval when GDELT gives no readable Retry-After,
      # since its rate-limit text asks for 5 seconds.
      def hold(headers, age: 0.0)
        seconds = RetryAfter.from_headers(headers, now: @clock.now.call) || Pacer::DEFAULT_INTERVAL
        @pacer.cooldown([seconds - age, 0.0].max)
        Hold.new(seconds: seconds, at: @clock.monotonic.call - age)
      end

      # The shortest wait before this phrase can be tried again: what is left
      # of the hold once the body has been read (so body time is not counted
      # twice), and never less than the pacer's interval after a request
      # finishes. Rounded up to the millisecond, so it is never early.
      # A delay too large to scale (or so large that a millisecond is below
      # its precision) is returned as it is.
      def round_up_to_millisecond(seconds)
        scaled = seconds * 1000
        return seconds unless scaled.finite? && scaled < MAX_EXACT_MILLISECONDS

        scaled.ceil / 1000.0
      end

      def remaining(held)
        left = held.seconds - (@clock.monotonic.call - held.at)
        round_up_to_millisecond([left, @pacer.interval].max)
      end
    end
  end
end
