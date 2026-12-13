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
    # buffer is checked after each fill, counting only through the next
    # newline: an unfinished line is refused as soon as it passes what is
    # left of the budget, and body bytes already buffered after a complete
    # line are not counted. Body data is read with `read`, so it is never
    # counted. Net::HTTP itself has no such limit.
    #
    # Deadline: once `stop_at` has passed, the next line read, body read or
    # fill raises DeadlineExceeded at once, even if input is ready or already
    # buffered, so no read can run past the deadline, net-http's own cleanup
    # reads included. Before that, each fill's read timeout is cut to the
    # time left.
    #
    # Reply seen: each line is checked and recorded by a ReplyTracker. The
    # blocking fill stays interruptible, but taking a line from the buffer
    # and recording it cannot be split by Thread#raise or Thread#kill, so a
    # status or Retry-After that was read is never lost.
    module SocketLimits
      Settings = Data.define(:header_bytes, :stop_at, :clock, :seen)
      # What the socket has read of the current reply's head so far.
      # `retry_after_at` is when (on the settings clock) Retry-After arrived.
      ReplySeen = Struct.new(:status, :retry_after, :retry_after_at) do
        # Seconds between Retry-After arriving and `now`, or nil if none did.
        def retry_after_age(now)
          retry_after_at && (now - retry_after_at)
        end
      end

      def self.install(socket, settings)
        socket.extend(self)
        socket.socket_limits = settings
        socket
      end

      attr_writer :socket_limits

      # Lines and body bytes already in the buffer are checked against the
      # deadline too, so a late reply stops even without another refill.
      # A line cut off by the connection closing is never taken as complete:
      # net-http reads header lines with ignore_eof, so "Retry-After: 3" and
      # then a close would otherwise count as a whole header.
      def readuntil(terminator, *)
        Thread.handle_interrupt(Object => :never) do
          check_deadline
          @line_terminator = terminator
          check_line_buffer
          take_line(super)
        ensure
          @line_terminator = nil
        end
      end

      def read(*)
        check_deadline
        super
      end

      private

      def rbuf_fill
        Thread.handle_interrupt(Object => :immediate) do
          cap_read_timeout
          result = super
          check_line_buffer if @line_terminator
          result
        end
      end

      def cap_read_timeout
        @uncapped_read_timeout ||= @read_timeout
        @read_timeout = [check_deadline, @uncapped_read_timeout].min
      end

      # Raises DeadlineExceeded once the deadline has passed; otherwise
      # returns the seconds left.
      def check_deadline
        left = @socket_limits.stop_at - @socket_limits.clock.call
        refuse(HttpClient::DeadlineExceeded, 'request deadline passed') unless left.positive?

        left
      end

      def take_line(line)
        raise EOFError, 'connection closed mid-line' unless line.end_with?(@line_terminator)

        count_line(line)
        line
      end

      def count_line(line)
        tracker.note(line)
        @line_bytes_read = line_bytes_read + line.bytesize
        refuse_headers if line_bytes_read > @socket_limits.header_bytes
      end

      def tracker
        @tracker ||= ReplyTracker.new(@socket_limits.seen, @socket_limits.clock)
      end

      # The bytes of the line being read, checked when the read starts and
      # after each fill: through the next terminator if one is buffered,
      # otherwise everything buffered.
      def check_line_buffer
        offset = @rbuf_offset || 0
        stop = @rbuf.index(@line_terminator, offset)
        pending = (stop ? stop + @line_terminator.bytesize : @rbuf.bytesize) - offset
        refuse_headers if line_bytes_read + pending > @socket_limits.header_bytes
      end

      def line_bytes_read
        @line_bytes_read || 0
      end

      def refuse_headers
        refuse(HttpClient::TooLarge, "headers larger than #{@socket_limits.header_bytes} bytes")
      end

      def refuse(error_class, message)
        raise error_class.new(message, status: @socket_limits.seen.status)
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
