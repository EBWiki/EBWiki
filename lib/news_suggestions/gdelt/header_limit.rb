# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Caps the bytes of a response's status line and headers as Net::HTTP
    # reads them from the socket, so an oversized header block is refused
    # before it is buffered whole. Net::HTTP itself has no such limit.
    #
    # It extends the Net::BufferedIO that Net::HTTP reads from. Every header
    # line comes through `readuntil` (`readline` uses it too), and the read
    # buffer is checked after each fill, so a single endless line cannot grow
    # without bound either. Counting stops at the blank line that ends the
    # headers, so body reads are not affected.
    module HeaderLimit
      # A buffer fill reads at most this many bytes past the headers.
      READ_SLACK = Net::BufferedIO::BUFSIZE

      def self.install(socket, limit)
        socket.extend(self)
        socket.header_limit_bytes = limit
        socket
      end

      attr_writer :header_limit_bytes

      def readuntil(*)
        line = super
        count_header_line(line) if @header_limit_bytes
        line
      end

      private

      def rbuf_fill
        result = super
        check_header_buffer if @header_limit_bytes
        result
      end

      def count_header_line(line)
        @header_bytes_read = header_bytes_read + line.bytesize
        refuse_headers if header_bytes_read > @header_limit_bytes
        @header_limit_bytes = nil if line.strip.empty?
      end

      def check_header_buffer
        unread = @rbuf.bytesize - (@rbuf_offset || 0)
        refuse_headers if header_bytes_read + unread > @header_limit_bytes + READ_SLACK
      end

      def header_bytes_read
        @header_bytes_read || 0
      end

      def refuse_headers
        raise HttpClient::TooLarge, "headers larger than #{@header_limit_bytes} bytes"
      end

      # Extends one Net::HTTP object, so every connection it opens, plain or
      # TLS, reads through HeaderLimit. It extends the instance rather than
      # subclassing Net::HTTP, so it works with whatever Net::HTTP class is
      # loaded (WebMock replaces it in tests).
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
