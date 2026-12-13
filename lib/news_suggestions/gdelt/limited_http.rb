# frozen_string_literal: true

require 'net/http'

module NewsSuggestions
  module Gdelt
    # Net::HTTP with HeaderLimit on every connection it opens, plain or TLS.
    class LimitedHTTP < Net::HTTP
      attr_accessor :header_limit_bytes

      private

      def connect
        super
        HeaderLimit.install(@socket, header_limit_bytes) if header_limit_bytes
      end
    end
  end
end
