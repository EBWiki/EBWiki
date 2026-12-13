# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Limits on the socket Net::HTTP reads from, applied as it reads.
    #
    # Line budget: every line read through `readuntil` (`readline` uses it
    # too) counts against `header_bytes`. That covers status lines and the
    # headers of every response block (a 103 block and the final one alike),
    # chunk-size lines and chunked trailers. While a line is being read the
    # buffer is checked after each fill, so one endless line cannot grow
    # without bound either. Body data is read with `read`, so it is never
    # counted. Net::HTTP itself has no such limit.
    #
    # Deadline: before each fill the read timeout is cut to the time left
    # before `stop_at`, so no read, including net-http's own cleanup reads
    # after an error, can outlast the request's deadline.
    #
    # The last status line seen is kept, so a limit error can say whether the
    # reply was a 429 (its Retry-After may never have been read).
    module SocketLimits
      Settings = Data.define(:header_bytes, :stop_at, :clock)

      # A buffer fill reads at most this many bytes past the current line.
      READ_SLACK = Net::BufferedIO::BUFSIZE
      # The shortest read timeout once the deadline has passed.
      MIN_READ_SECONDS = 0.001
      STATUS_LINE = %r{\AHTTP/\S+ (\d{3})}

      def self.install(socket, settings)
        socket.extend(self)
        socket.socket_limits = settings
        socket
      end

      attr_writer :socket_limits

      def readuntil(*)
        @reading_line = true
        line = super
        count_line(line)
        line
      ensure
        @reading_line = false
      end

      private

      def rbuf_fill
        cap_read_timeout
        result = super
        check_line_buffer if @reading_line
        result
      end

      def cap_read_timeout
        @uncapped_read_timeout ||= @read_timeout
        left = @socket_limits.stop_at - @socket_limits.clock.call
        @read_timeout = [@uncapped_read_timeout, [left, MIN_READ_SECONDS].max].min
      end

      def count_line(line)
        status = line[STATUS_LINE, 1]
        @last_status = status.to_i if status
        @line_bytes_read = line_bytes_read + line.bytesize
        refuse_headers if line_bytes_read > @socket_limits.header_bytes
      end

      def check_line_buffer
        unread = @rbuf.bytesize - (@rbuf_offset || 0)
        refuse_headers if line_bytes_read + unread > @socket_limits.header_bytes + READ_SLACK
      end

      def line_bytes_read
        @line_bytes_read || 0
      end

      def refuse_headers
        raise HttpClient::TooLarge.new("headers larger than #{@socket_limits.header_bytes} bytes",
                                       status: @last_status)
      end

      # Extends one Net::HTTP object, so every connection it opens, plain or
      # TLS, reads through SocketLimits. It extends the instance rather than
      # subclassing Net::HTTP, so it works with whatever Net::HTTP class is
      # loaded (WebMock replaces it in tests). HttpClient turns proxies off,
      # so no proxy CONNECT reply is read before the limits are in place.
      module Connection
        attr_accessor :socket_limits

        private

        def connect
          super
          SocketLimits.install(@socket, socket_limits) if socket_limits
        end
      end
    end
  end
end
