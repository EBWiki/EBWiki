# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # A strict chunked-body reader for one Net::HTTPResponse, attached with
    # `reply.extend(StrictChunks)` so no other response is affected.
    #
    # Net::HTTP's own reader takes the first run of hex digits on a chunk-size
    # line ("2xyz" reads as 2) and drops the two bytes after each chunk
    # without checking them, so a malformed reply could still decode to valid
    # JSON. Here a size line must be hex digits, optionally followed by a
    # chunk extension, and end in CRLF, and each chunk must be followed by
    # CRLF. Anything else raises Net::HTTPBadResponse. Trailer lines are read
    # and ignored, as before.
    module StrictChunks
      SIZE_LINE = /\A(\h{1,16})(?:[ \t]*;[^\r\n]*)?\r\n\z/
      CRLF = "\r\n"

      private

      # Overrides Net::HTTPResponse#read_chunked, which read_body calls for a
      # chunked reply.
      def read_chunked(dest, chunk_data_io)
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
  end
end
