# frozen_string_literal: true

require 'net/http'
require 'uri'

module NewsSuggestions
  module Gdelt
    # A small GET client with short timeouts. Any object with the same `get`
    # method can stand in for it, which is how specs avoid the network.
    class HttpClient
      Response = Data.define(:code, :body, :headers)

      DEFAULT_TIMEOUT = 10

      def initialize(timeout: DEFAULT_TIMEOUT)
        @timeout = timeout
      end

      # Returns a Response with an Integer code, the body and lowercase header
      # names. Network failures raise; Source turns them into an error result.
      def get(url)
        uri = URI.parse(url)
        options = { use_ssl: uri.scheme == 'https', open_timeout: @timeout, read_timeout: @timeout }
        reply = Net::HTTP.start(uri.host, uri.port, **options) do |http|
          http.request(Net::HTTP::Get.new(uri))
        end
        Response.new(code: reply.code.to_i, body: reply.body.to_s, headers: reply.to_hash)
      end
    end
  end
end
