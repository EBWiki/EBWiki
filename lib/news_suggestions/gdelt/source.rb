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
    # too slow or badly compressed, or a network failure is "failed". Nothing is raised for those, so one bad phrase does not stop
    # the others.
    class Source
      # Failures of one request that must not stop the other phrases,
      # including a corrupt compressed body (Zlib::Error) and HttpClient's
      # size and deadline limits.
      FETCH_ERRORS = [IOError, SocketError, SystemCallError, Timeout::Error,
                      OpenSSL::SSL::SSLError, Net::HTTPBadResponse, URI::InvalidURIError,
                      Zlib::Error, HttpClient::LimitError].freeze

      def initialize(http: HttpClient.new, request: Request.new, parser: Parser.new,
                     pacer: Pacer.shared, now: -> { Time.now.utc })
        @http = http
        @request = request
        @parser = parser
        @pacer = pacer
        @now = now
      end

      # The request and its reply handling run inside the pacer's turn, so a
      # 429's cooldown is in place before any other request starts. While a
      # long cooldown is still running, the phrase comes back throttled at
      # once, without a request.
      def call(query)
        url = @request.url(query)
        @pacer.run { result_for(query, @http.get(url)) }
      rescue Pacer::Busy => e
        FetchResult.throttled(query, e.seconds)
      rescue *FETCH_ERRORS => e
        FetchResult.failed(query, "#{e.class}: #{e.message}")
      end

      private

      def result_for(query, response)
        case response.code
        when 200 then FetchResult.ok(query, @parser.call(response.body))
        when 429 then throttled(query, response)
        else FetchResult.failed(query, "HTTP #{response.code}")
        end
      rescue Parser::Error => e
        FetchResult.failed(query, e.message)
      end

      # Waits at least the pacer's interval when GDELT gives no readable
      # Retry-After, since its rate-limit text asks for 5 seconds.
      def throttled(query, response)
        seconds = RetryAfter.from_headers(response.headers, now: @now.call) ||
                  Pacer::DEFAULT_INTERVAL
        @pacer.cooldown(seconds)
        FetchResult.throttled(query, seconds)
      end
    end
  end
end
