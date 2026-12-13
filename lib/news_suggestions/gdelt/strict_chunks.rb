# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # A strict chunked-body reader for replies read through SocketLimits.
    #
    # Net::HTTP's own reader takes the first run of hex digits on a chunk-size
    # line ("2xyz" reads as 2) and drops the two bytes after each chunk
    # without checking them, so a malformed reply could still decode to valid
    # JSON. Here a size line must be hex digits, optionally followed by a
    # chunk extension, and end in CRLF, and each chunk must be followed by
    # CRLF. Anything else raises Net::HTTPBadResponse. Trailer lines are read
    # and ignored, as before.
    #
    # It is prepended to Net::HTTPResponse, because the body can be read
    # inside Net::HTTP#request before HttpClient sees the reply (WebMock does
    # this for real requests). It applies only when the reply's socket has
    # SocketLimits installed, which only HttpClient does; every other
    # response is read by Net::HTTP as before.
    module StrictChunks
      SIZE_LINE = /\A(\h{1,16})(?:[ \t]*;[^\r\n]*)?\r\n\z/
      CRLF = "\r\n"

      private

      def read_chunked(dest, chunk_data_io)
        return super unless @socket.is_a?(SocketLimits)

        loop do
          size = chunk_size(@socket.readuntil("\n"))
          break if size.zero?

          chunk_data_io.read(size, dest)
          raise Net::HTTPBadResponse, 'missing CRLF after chunk' unless @socket.read(2) == CRLF
        end
        loop { break if @socket.readline.empty? }
      end

      def chunk_size(line)
        hex = line[SIZE_LINE, 1]
        raise Net::HTTPBadResponse, 'malformed chunk size line' unless hex

        hex.hex
      end
    end

    Net::HTTPResponse.prepend(StrictChunks)
  end
end
