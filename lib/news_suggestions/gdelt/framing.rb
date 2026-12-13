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
    # HttpClient asks for the body uncompressed. Raises Net::HTTPBadResponse.
    module Framing
      PLAIN_LENGTH = /\A\d+\z/

      module_function

      def check!(headers)
        raise Net::HTTPBadResponse, 'unexpected Content-Encoding' if compressed?(headers)
        raise Net::HTTPBadResponse, 'unsupported Transfer-Encoding' unless plain_transfer?(headers)
        raise Net::HTTPBadResponse, 'invalid Content-Length' unless valid_length?(headers)
      end

      def compressed?(headers)
        encodings = Array(headers['content-encoding']).map { |value| value.strip.downcase }
        (encodings - %w[identity]).any?
      end

      # When present, Transfer-Encoding must be exactly one `chunked` once case
      # and surrounding spaces are ignored. Empty fields and empty list
      # entries count, so "" and "chunked, " are refused.
      def plain_transfer?(headers)
        return true unless headers.key?('transfer-encoding')

        codings = Array(headers['transfer-encoding']).flat_map { |value| value.split(',', -1) }
        codings.map { |coding| coding.strip.downcase } == %w[chunked]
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
