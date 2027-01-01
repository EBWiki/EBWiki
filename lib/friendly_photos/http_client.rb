# frozen_string_literal: true

require 'json'
require 'net/http'
require 'uri'
require_relative 'request_error'

module FriendlyPhotos
  class HttpClient
    TIMEOUT = 8
    RETRYABLE_CODES = %w[429 500 502 503 504].freeze
    MAX_WAIT = 30

    # retries: how many more times to try a request that failed with a busy or
    # server status (429, 5xx) or a network error. The default is no retry.
    # sleeper: callable(seconds), injectable for tests.
    def initialize(user_agent:, retries: 0, sleeper: ->(seconds) { sleep(seconds) })
      @user_agent = user_agent
      @retries = retries
      @sleeper = sleeper
    end

    def get_json(url, params)
      attempt = 0
      begin
        attempt += 1
        response_json(fetch(url, params))
      rescue RetryableError => e
        raise RequestError, e.message if attempt > @retries

        @sleeper.call(wait_seconds(e.retry_after, attempt))
        retry
      end
    end

    private

    # A failure worth trying again; get_json turns it into a RequestError once
    # the retries run out.
    class RetryableError < StandardError
      attr_reader :retry_after

      def initialize(message, retry_after: nil)
        super(message)
        @retry_after = retry_after
      end
    end

    def response_json(response)
      code = response.code.to_s
      if RETRYABLE_CODES.include?(code)
        raise RetryableError.new("http_#{code}", retry_after: response['Retry-After'])
      end
      raise RequestError, "http_#{code}" unless response.is_a?(Net::HTTPSuccess)

      parse(response.body)
    rescue JSON::ParserError
      raise RequestError, 'invalid_json'
    end

    def wait_seconds(retry_after, attempt)
      given = Integer(retry_after.to_s, exception: false)
      (given || (2**attempt)).clamp(1, MAX_WAIT)
    end

    def fetch(url, params)
      perform(url, params)
    rescue StandardError => e
      raise if e.is_a?(RequestError)

      raise RetryableError, 'network_error'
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
