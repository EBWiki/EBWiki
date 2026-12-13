# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Caps the bytes Net::HTTP reads as lines from a connection: status
    # lines and headers of every response block (a 103 Early Hints block and
    # the final one alike), chunk-size lines and chunked trailers. An
    # oversized header block is refused while it is read, before it is
    # buffered whole. Net::HTTP itself has no such limit.
    #
    # It extends the Net::BufferedIO that Net::HTTP reads from. Every line
    # comes through `readuntil` (`readline` uses it too), and while a line is
    # being read the buffer is checked after each fill, so one endless line
    # cannot grow without bound either. Body data is read with `read`, not
    # as lines, so it is never counted.
    module HeaderLimit
      # A buffer fill reads at most this many bytes past the current line.
      READ_SLACK = Net::BufferedIO::BUFSIZE

      def self.install(socket, limit)
        socket.extend(self)
        socket.header_limit_bytes = limit
        socket
      end

      attr_writer :header_limit_bytes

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
        result = super
        check_line_buffer if @reading_line
        result
      end

      def count_line(line)
        @line_bytes_read = line_bytes_read + line.bytesize
        refuse_headers if line_bytes_read > @header_limit_bytes
      end

      def check_line_buffer
        unread = @rbuf.bytesize - (@rbuf_offset || 0)
        refuse_headers if line_bytes_read + unread > @header_limit_bytes + READ_SLACK
      end

      def line_bytes_read
        @line_bytes_read || 0
      end

      def refuse_headers
        raise HttpClient::TooLarge, "headers larger than #{@header_limit_bytes} bytes"
      end

      # Extends one Net::HTTP object, so every connection it opens, plain or
      # TLS, reads through HeaderLimit. It extends the instance rather than
      # subclassing Net::HTTP, so it works with whatever Net::HTTP class is
      # loaded (WebMock replaces it in tests). HttpClient turns proxies off,
      # so no proxy CONNECT reply is read before the limit is in place.
      module Connection
        attr_accessor :header_limit_bytes

        private

        def connect
          super
          HeaderLimit.install(@socket, header_limit_bytes) if header_limit_bytes
        end
      end
    end
  end
end
