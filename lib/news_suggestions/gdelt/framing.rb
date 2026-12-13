# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Checks a reply's framing headers before any of its body is read.
    #
    # Net::HTTP reads only the first run of digits in Content-Length ("2junk"
    # is 2) and joins repeated values, so the length is checked here: a plain
    # number, the same in every repeat, and never together with
    # Transfer-Encoding. Transfer-Encoding itself may only be `chunked`, the
    # one coding Net::HTTP decodes; any other coding, or a list, could leave
    # coded bytes looking like a body. A compressed reply is refused, since
    # HttpClient asks for the body uncompressed. Content-Range is refused:
    # HttpClient never asks for a range, and without Content-Length
    # Net::HTTP would read only the range's length, so a prefix of the body
    # could pass as the whole reply. Raises Net::HTTPBadResponse.
    module Framing
      PLAIN_LENGTH = /\A\d+\z/

      module_function

      def check!(headers)
        raise Net::HTTPBadResponse, 'unexpected Content-Encoding' if compressed?(headers)
        raise Net::HTTPBadResponse, 'unsupported Transfer-Encoding' unless plain_transfer?(headers)
        raise Net::HTTPBadResponse, 'invalid Content-Length' unless valid_length?(headers)
        raise Net::HTTPBadResponse, 'unexpected Content-Range' if headers.key?('content-range')
      end

      # The parsed headers, counted again after the wire-level limit in
      # SocketLimits. Raises HttpClient::TooLarge.
      def check_size!(headers, max_bytes)
        size = headers.sum do |name, values|
          Array(values).sum { |value| name.bytesize + value.bytesize }
        end
        raise HttpClient::TooLarge, "headers larger than #{max_bytes} bytes" if size > max_bytes
      end

      def compressed?(headers)
        encodings = Array(headers['content-encoding']).map { |value| value.strip.downcase }
        (encodings - %w[identity]).any?
      end

      # When present, Transfer-Encoding must be a single header field whose
      # value, trimmed, is `chunked` in any letter case. A second field, even
      # an empty one, or a list in one field is refused.
      def plain_transfer?(headers)
        return true unless headers.key?('transfer-encoding')

        fields = Array(headers['transfer-encoding'])
        fields.size == 1 && fields.first.strip.casecmp?('chunked')
      end

      def valid_length?(headers)
        lengths = Array(headers['content-length']).map(&:strip)
        return true if lengths.empty?

        lengths.all? { |length| length.match?(PLAIN_LENGTH) } && lengths.uniq.size == 1 &&
          !headers.key?('transfer-encoding')
      end
    end
  end
end
