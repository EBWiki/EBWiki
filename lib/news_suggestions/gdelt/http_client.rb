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
    #   The status line and headers may not exceed `max_header_bytes`; that
    #   is counted on the wire as they are read (SocketLimits), and checked
    #   again on the parsed headers.
    # - The body is asked for uncompressed (Accept-Encoding: identity), and a
    #   compressed reply is refused.
    # - A Content-Length that is not a plain number, that repeats with
    #   different values, or that comes with Transfer-Encoding is refused
    #   before any of the body is read.
    # - Net::HTTP's own retry of idempotent requests is off, so every request
    #   that reaches GDELT has gone through the pacer.
    # - Connections are direct; proxies from the environment are ignored.
    # - When the headers arrive, before any of the body is read, the status
    #   and headers are yielded to the caller's block, so a rate-limit reply
    #   can act on its Retry-After even if its body later fails. The deadline
    #   only interrupts blocking I/O (connecting and reading), so it can never
    #   fire between a reply arriving and the block handling its headers.
    class HttpClient
      Response = Data.define(:code, :body, :headers)

      # `status` is the reply's status code when the headers broke a limit
      # after the status line was read (so a 429 can still be honoured).
      class LimitError < StandardError
        attr_reader :status

        def initialize(message = nil, status: nil)
          @status = status
          super(message)
        end
      end

      class TooLarge < LimitError; end
      class DeadlineExceeded < LimitError; end

      DEFAULT_TIMEOUT = 10
      DEFAULT_DEADLINE = 30
      DEFAULT_MAX_BYTES = 2_000_000
      DEFAULT_MAX_HEADER_BYTES = 64 * 1024
      RATE_LIMITED = 429
      PLAIN_LENGTH = /\A\d+\z/

      def initialize(timeout: DEFAULT_TIMEOUT, deadline: DEFAULT_DEADLINE,
                     max_bytes: DEFAULT_MAX_BYTES, max_header_bytes: DEFAULT_MAX_HEADER_BYTES,
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @timeout = timeout
        @deadline = deadline
        @max_bytes = max_bytes
        @max_header_bytes = max_header_bytes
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
      rescue Net::ReadTimeout
        # A read cut short by the deadline-capped read timeout.
        raise DeadlineExceeded, deadline_message if @clock.call >= stop_at

        raise
      end

      private

      # The timeout only interrupts blocking reads, so CPU-only steps (the
      # header block, an already buffered body) are checked against the same
      # deadline here, and a late reply never comes back as a success.
      def fetch(uri, stop_at, &)
        response = nil
        connection(uri, stop_at).start do |http|
          http.request(uncompressed_get(uri)) { |reply| response = handle(reply, stop_at, &) }
        end
        check_deadline(stop_at)
        response
      end

      def handle(reply, stop_at, &)
        code = reply.code.to_i
        headers = reply.to_hash
        announce(code, headers, stop_at, &)
        check_framing(headers)
        Response.new(code: code, body: read_limited(reply), headers: headers)
      end

      # A 429 is handed over first, so its hold is recorded even when the
      # header or deadline checks then fail. Any other reply is checked
      # first, so a late or oversized reply never reaches the caller's block.
      def announce(code, headers, stop_at)
        yield code, headers if code == RATE_LIMITED && block_given?
        check_header_size(headers)
        check_deadline(stop_at)
        yield code, headers if code != RATE_LIMITED && block_given?
      end

      def check_header_size(headers)
        size = headers.sum do |name, values|
          Array(values).sum { |value| name.bytesize + value.bytesize }
        end
        raise TooLarge, "headers larger than #{@max_header_bytes} bytes" if size > @max_header_bytes
      end

      # Asking for the body as is means no decompressor runs, so a truncated
      # compressed stream can never pass as a complete reply.
      def uncompressed_get(uri)
        request = Net::HTTP::Get.new(uri)
        request['Accept-Encoding'] = 'identity'
        request
      end

      # Net::HTTP reads only the first run of digits ("2junk" is 2) and joins
      # repeated values, so the framing is checked here. A compressed reply
      # is refused, since none was asked for.
      def check_framing(headers)
        raise Net::HTTPBadResponse, 'unexpected Content-Encoding' if compressed?(headers)
        raise Net::HTTPBadResponse, 'invalid Content-Length' unless valid_length?(headers)
      end

      def compressed?(headers)
        encodings = Array(headers['content-encoding']).map { |value| value.strip.downcase }
        (encodings - %w[identity]).any?
      end

      def valid_length?(headers)
        lengths = Array(headers['content-length']).map(&:strip)
        return true if lengths.empty?

        lengths.all? { |length| length.match?(PLAIN_LENGTH) } && lengths.uniq.size == 1 &&
          !headers.key?('transfer-encoding')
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

      # Proxies from the environment (http_proxy, https_proxy) are ignored:
      # the nil proxy address makes a direct connection. Net::HTTP reads a
      # proxy's CONNECT reply before any socket wrapper can be installed, so
      # that reply would escape the header limit. GDELT is a public host.
      def connection(uri, stop_at = @clock.call + @deadline)
        http = Net::HTTP.new(uri.host, uri.port, nil)
        http.extend(SocketLimits::Connection)
        http.socket_limits = SocketLimits::Settings.new(header_bytes: @max_header_bytes,
                                                        stop_at: stop_at, clock: @clock)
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
