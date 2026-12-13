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
      # Net::HTTP's own retry of idempotent requests is off, so every request
      # that reaches GDELT has gone through the pacer.
      def get(url)
        uri = URI.parse(url)
        reply = connection(uri).start { |http| http.request(Net::HTTP::Get.new(uri)) }
        Response.new(code: reply.code.to_i, body: reply.body.to_s, headers: reply.to_hash)
      end

      private

      def connection(uri)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == 'https'
        http.open_timeout = @timeout
        http.read_timeout = @timeout
        http.max_retries = 0
        http
      end
    end
  end
end
