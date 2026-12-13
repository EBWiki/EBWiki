# frozen_string_literal: true

require 'net/http'
require 'uri'

module NewsSuggestions
  module Gdelt
    # A small GET client with hard limits. Any object with the same `get`
    # method can stand in for it, which is how specs avoid the network.
    #
    # - Each connect and read step times out after `timeout` seconds.
    # - The whole request, body included, must finish within `deadline`
    #   seconds, so a server that trickles bytes cannot hold the pacer.
    # - The decoded body is read in chunks and may not exceed `max_bytes`.
    # - Net::HTTP's own retry of idempotent requests is off, so every request
    #   that reaches GDELT has gone through the pacer.
    class HttpClient
      Response = Data.define(:code, :body, :headers)

      class LimitError < StandardError; end
      class TooLarge < LimitError; end
      class DeadlineExceeded < LimitError; end

      DEFAULT_TIMEOUT = 10
      DEFAULT_DEADLINE = 30
      DEFAULT_MAX_BYTES = 2_000_000

      def initialize(timeout: DEFAULT_TIMEOUT, deadline: DEFAULT_DEADLINE,
                     max_bytes: DEFAULT_MAX_BYTES,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @timeout = timeout
        @deadline = deadline
        @max_bytes = max_bytes
        @clock = clock
      end

      # Returns a Response with an Integer code, the body and lowercase header
      # names. Network failures and LimitError raise; Source turns them into
      # a failed result.
      def get(url)
        uri = URI.parse(url)
        stop_at = @clock.call + @deadline
        response = nil
        connection(uri).start do |http|
          http.request(Net::HTTP::Get.new(uri)) do |reply|
            body = read_limited(reply, stop_at)
            response = Response.new(code: reply.code.to_i, body: body, headers: reply.to_hash)
          end
        end
        response
      end

      private

      def read_limited(reply, stop_at)
        body = +''
        reply.read_body do |chunk|
          body << chunk
          raise TooLarge, "reply larger than #{@max_bytes} bytes" if body.bytesize > @max_bytes
          raise DeadlineExceeded, "reply took longer than #{@deadline}s" if @clock.call > stop_at
        end
        body
      end

      def connection(uri)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == 'https'
        http.open_timeout = @timeout
        http.read_timeout = @timeout
        http.max_retries = 0
        http
      end
    end
  end
end
