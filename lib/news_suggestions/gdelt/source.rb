# frozen_string_literal: true

require 'net/http'
require 'openssl'
require 'timeout'

module NewsSuggestions
  module Gdelt
    # Searches GDELT for one phrase and returns a FetchResult.
    #
    # A 200 reply is parsed into Candidates (an empty list when GDELT found
    # nothing). A 429 reply is "throttled": GDELT sends it as plain text, so it
    # is never parsed and never read as zero results. Any other reply, a body
    # that is not a JSON object, or a network failure is "failed". Nothing is
    # raised for those, so one bad phrase does not stop the others.
    class Source
      NETWORK_ERRORS = [IOError, SocketError, SystemCallError, Timeout::Error,
                        OpenSSL::SSL::SSLError, Net::HTTPBadResponse, URI::InvalidURIError].freeze

      def initialize(http: HttpClient.new, request: Request.new, parser: Parser.new,
                     pacer: Pacer.new)
        @http = http
        @request = request
        @parser = parser
        @pacer = pacer
      end

      def call(query)
        url = @request.url(query)
        @pacer.wait
        result_for(query, @http.get(url))
      rescue *NETWORK_ERRORS => e
        FetchResult.failed(query, "#{e.class}: #{e.message}")
      end

      private

      def result_for(query, response)
        case response.code
        when 200 then FetchResult.ok(query, @parser.call(response.body))
        when 429 then FetchResult.throttled(query, retry_after(response.headers))
        else FetchResult.failed(query, "HTTP #{response.code}")
        end
      rescue Parser::Error => e
        FetchResult.failed(query, e.message)
      end

      # Seconds from a Retry-After header, or the pacer's interval if GDELT
      # sent none. Header values may be strings or arrays of strings.
      def retry_after(headers)
        value = Array(headers.to_h.find { |name, _| name.to_s.casecmp?('retry-after') }&.last).first
        seconds = Integer(value.to_s, exception: false)
        seconds&.positive? ? seconds : Pacer::DEFAULT_INTERVAL.to_i
      end
    end
  end
end
