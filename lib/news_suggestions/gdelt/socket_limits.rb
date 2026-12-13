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
    # Deadline: once `stop_at` has passed, the next line read, body read or
    # fill raises DeadlineExceeded at once, even if input is ready or already
    # buffered, so no read can run past the deadline, net-http's own cleanup
    # reads included. Before that, each fill's read timeout is cut to the
    # time left.
    #
    # Reply seen: the status of the latest status line, and a Retry-After
    # read in that block's headers, are written to `seen` as they arrive, so
    # a 429 that breaks off before its headers are handed over can still be
    # honoured. Only the line where a reply starts is read as a status line:
    # after a 1xx block another reply follows, but once the final headers
    # end, `seen` is frozen, so chunk sizes and trailers never change it.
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

      # A buffer fill reads at most this many bytes past the current line.
      READ_SLACK = Net::BufferedIO::BUFSIZE
      # The whole line must have the shape Net::HTTPResponse accepts: an
      # optional version, whitespace, exactly three digits, then the end or
      # whitespace and a reason. "HTTP/1.1 4290" records no status.
      STATUS_LINE = %r{\AHTTP(?:/\d+\.\d+)?\s+(\d\d\d)(?:\s+.*)?\z}i
      RETRY_AFTER_LINE = /\Aretry-after[ \t]*:(.*)\z/im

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
        check_deadline
        @reading_line = true
        line = super
        raise EOFError, 'connection closed mid-line' unless line.end_with?(terminator)

        count_line(line)
        line
      ensure
        @reading_line = false
      end

      def read(*)
        check_deadline
        super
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
        @read_timeout = [check_deadline, @uncapped_read_timeout].min
      end

      # Raises DeadlineExceeded once the deadline has passed; otherwise
      # returns the seconds left.
      def check_deadline
        left = @socket_limits.stop_at - @socket_limits.clock.call
        refuse(HttpClient::DeadlineExceeded, 'request deadline passed') unless left.positive?

        left
      end

      def count_line(line)
        note_reply(line)
        @line_bytes_read = line_bytes_read + line.bytesize
        refuse_headers if line_bytes_read > @socket_limits.header_bytes
      end

      def note_reply(line)
        seen = @socket_limits.seen
        case @reply_part || :status
        when :status then note_status(seen, line.chomp[STATUS_LINE, 1])
        when :head then note_header(seen, line)
        end
      end

      # A line net-http would refuse as a status line ends tracking too.
      def note_status(seen, status)
        seen.status = status&.to_i
        seen.retry_after = seen.retry_after_at = nil
        @retry_after_open = false
        @reply_part = status ? :head : :body
      end

      # A 1xx block is followed by another reply; any other ends tracking.
      # A line starting with a space or tab continues the header before it,
      # joined the way net-http joins it, so a Retry-After folded onto the
      # next line is still kept if the reply then breaks off.
      def note_header(seen, line)
        if line.strip.empty?
          @reply_part = (100..199).cover?(seen.status) ? :status : :body
        elsif line.start_with?(' ', "\t")
          fold_retry_after(seen, line.strip) if @retry_after_open
        else
          @retry_after_open = false
          value = line[RETRY_AFTER_LINE, 1] unless seen.retry_after
          note_retry_after(seen, value.strip) if value
        end
      end

      def note_retry_after(seen, value)
        seen.retry_after = value
        seen.retry_after_at = @socket_limits.clock.call
        @retry_after_open = true
      end

      def fold_retry_after(seen, more)
        note_retry_after(seen, [seen.retry_after, more].reject(&:empty?).join(' '))
      end

      def check_line_buffer
        unread = @rbuf.bytesize - (@rbuf_offset || 0)
        refuse_headers if line_bytes_read + unread > @socket_limits.header_bytes + READ_SLACK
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
