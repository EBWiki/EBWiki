# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'request_error'

module FriendlyPhotos
  class HttpClient
    TIMEOUT = 8

    def initialize(user_agent:)
      @user_agent = user_agent
    end

    def get_json(url, params)
      response = fetch(url, params)
      raise RequestError, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

      parse(response.body)
    rescue JSON::ParserError
      raise RequestError, 'invalid_json'
    end

    private

    def fetch(url, params)
      perform(url, params)
    rescue StandardError => e
      raise if e.is_a?(RequestError)

      raise RequestError, 'network_error'
    end

    def perform(url, params)
      uri = build_uri(url, params)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == 'https'
      http.open_timeout = TIMEOUT
      http.read_timeout = TIMEOUT
      http.request(build_request(uri))
    end

    def build_uri(url, params)
      uri = URI(url)
      uri.query = URI.encode_www_form(params)
      uri
    end

    def build_request(uri)
      request = Net::HTTP::Get.new(uri)
      request['User-Agent'] = @user_agent
      request['Accept'] = 'application/json'
      request
    end

    def parse(body)
      JSON.parse(body)
    end
  end
end
