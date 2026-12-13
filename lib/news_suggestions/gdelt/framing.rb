# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Checks a reply's framing headers before any of its body is read.
    #
    # Net::HTTP reads only the first run of digits in Content-Length ("2junk"
    # is 2) and joins repeated values, so the length is checked here: a plain
    # number, the same in every repeat, and never together with
    # Transfer-Encoding. A compressed reply is refused, since HttpClient asks
    # for the body uncompressed. Raises Net::HTTPBadResponse.
    module Framing
      PLAIN_LENGTH = /\A\d+\z/

      module_function

      def check!(headers)
        raise Net::HTTPBadResponse, 'unexpected Content-Encoding' if compressed?(headers)
        raise Net::HTTPBadResponse, 'invalid Content-Length' unless valid_length?(headers)
      end

      def compressed?(headers)
        encodings = Array(headers['content-encoding']).map { |value| value.strip.downcase }
        (encodings - %w[identity]).any?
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
