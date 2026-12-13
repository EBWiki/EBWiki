# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # A strict chunked-body reader for replies read through SocketLimits.
    #
    # Net::HTTP's own reader takes the first run of hex digits on a chunk-size
    # line ("2xyz" reads as 2) and drops the two bytes after each chunk
    # without checking them, so a malformed reply could still decode to valid
    # JSON. Here a size line must be hex digits, optionally followed by
    # well-formed chunk extensions (`;name` or `;name=value`, the value a
    # token or a quoted string of HTTP text bytes), and end in CRLF; each chunk must be followed
    # by CRLF; and each trailer line, and the empty line that ends them, must
    # be a header field ending in CRLF. Anything else raises
    # Net::HTTPBadResponse. Trailer fields are otherwise ignored.
    #
    # It is prepended to Net::HTTPResponse, because the body can be read
    # inside Net::HTTP#request before HttpClient sees the reply (WebMock does
    # this for real requests). It applies only when the reply's socket has
    # SocketLimits installed, which only HttpClient does; every other
    # response is read by Net::HTTP as before.
    module StrictChunks
      TOKEN = /[!$%&'*+.^_`|~0-9A-Za-z#-]+/
      # HTTP's qdtext and quoted-pair: tab, space, visible ASCII and bytes
      # 0x80-0xFF; never another control byte or DEL.
      QDTEXT = /[^\x00-\x08\x0A-\x1F\x7F"\\]/
      QUOTED_PAIR = /\\[^\x00-\x08\x0A-\x1F\x7F]/
      QUOTED = /"(?:#{QDTEXT}|#{QUOTED_PAIR})*"/
      EXTENSION = /[ \t]*;[ \t]*#{TOKEN}(?:[ \t]*=[ \t]*(?:#{TOKEN}|#{QUOTED}))?/
      # At most 16 significant digits; leading zeros are allowed (the header
      # byte budget still bounds the line).
      SIZE_LINE = /\A0*(\h{1,16})(?:#{EXTENSION})*\r\n\z/
      # A field value: tab, space, visible ASCII and bytes 0x80-0xFF.
      TRAILER_LINE = /\A#{TOKEN}:[^\x00-\x08\x0A-\x1F\x7F]*\r\n\z/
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
        read_trailers
      end

      def read_trailers
        loop do
          line = @socket.readuntil("\n")
          break if line == CRLF
          raise Net::HTTPBadResponse, 'malformed chunked trailer' unless line.match?(TRAILER_LINE)
        end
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
