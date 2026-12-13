# frozen_string_literal: true

require 'net/http'
require 'timeout'
require 'uri'

module NewsSuggestions
  module Gdelt
    # A small GET client with hard limits. Any object with the same `get`
    # method can stand in for it, which is how specs avoid the network.
    #
    # - One deadline (`deadline` seconds) covers the whole request:
    #   connecting, the headers and the body. A server that is slow at any
    #   step cannot hold the pacer past it.
    # - The decoded body is read in chunks and may not exceed `max_bytes`.
    # - Net::HTTP's own retry of idempotent requests is off, so every request
    #   that reaches GDELT has gone through the pacer.
    # - When the headers arrive, before any of the body is read, the status
    #   and headers are yielded to the caller's block, so a rate-limit reply
    #   can act on its Retry-After even if its body later fails. The deadline
    #   only interrupts blocking I/O (connecting and reading), so it can never
    #   fire between a reply arriving and the block handling its headers.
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
      def get(url, &)
        uri = URI.parse(url)
        stop_at = @clock.call + @deadline
        Thread.handle_interrupt(DeadlineExceeded => :on_blocking) do
          Timeout.timeout(@deadline, DeadlineExceeded, deadline_message) do
            fetch(uri, stop_at, &)
          end
        end
      end

      private

      # The timeout only interrupts blocking reads, so CPU-only steps (the
      # header block, an already buffered body) are checked against the same
      # deadline here, and a late reply never comes back as a success.
      def fetch(uri, stop_at, &)
        response = nil
        connection(uri).start do |http|
          http.request(Net::HTTP::Get.new(uri)) { |reply| response = handle(reply, stop_at, &) }
        end
        check_deadline(stop_at)
        response
      end

      def handle(reply, stop_at)
        headers = reply.to_hash
        yield reply.code.to_i, headers if block_given?
        check_deadline(stop_at)
        Response.new(code: reply.code.to_i, body: read_limited(reply), headers: headers)
      end

      def check_deadline(stop_at)
        raise DeadlineExceeded, deadline_message if @clock.call > stop_at
      end

      def deadline_message
        "request took longer than #{@deadline}s"
      end

      def read_limited(reply)
        body = +''
        reply.read_body do |chunk|
          body << chunk
          raise TooLarge, "reply larger than #{@max_bytes} bytes" if body.bytesize > @max_bytes
        end
        body
      end

      def connection(uri)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == 'https'
        http.open_timeout = @timeout
        http.read_timeout = @timeout
        http.max_retries = 0
        http.ignore_eof = false
        http
      end
    end
  end
end
