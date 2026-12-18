# frozen_string_literal: true

require 'ipaddr'
require 'net/http'
require 'uri'
require_relative 'request_error'

module FriendlyPhotos
  # Fetches a web page as text: follows a few redirects, stops reading at a
  # size limit, and refuses addresses that point into a private network.
  # Errors come back as RequestError with a short code (http_404,
  # network_error, too_many_redirects, blocked_address, not_html).
  class PageFetcher
    Page = Struct.new(:url, :body, keyword_init: true)

    TIMEOUT = 10
    MAX_REDIRECTS = 4
    MAX_BYTES = 2_000_000
    RETRYABLE_CODES = %w[429 500 502 503 504].freeze
    HTML_TYPES = %r{\A\s*(text/html|application/xhtml\+xml)}i
    PRIVATE_HOSTS = /\A(localhost|.*\.local|.*\.internal|metadata\.google\.internal)\z/i

    # sleeper: callable(seconds), injectable for tests.
    def initialize(user_agent:, retries: 1, sleeper: ->(seconds) { sleep(seconds) })
      @user_agent = user_agent
      @retries = retries
      @sleeper = sleeper
    end

    def get(url)
      attempt = 0
      begin
        attempt += 1
        follow(url)
      rescue RequestError => e
        raise unless retryable?(e) && attempt <= @retries

        @sleeper.call(2**attempt)
        retry
      end
    end

    private

    def retryable?(error)
      code = error.message.delete_prefix('http_')
      error.message == 'network_error' || RETRYABLE_CODES.include?(code)
    end

    def follow(url)
      current = url
      (MAX_REDIRECTS + 1).times do
        response = request(current)
        return page_from(current, response) unless response.is_a?(Net::HTTPRedirection)

        current = redirect_target(current, response['Location'])
      end
      raise RequestError, 'too_many_redirects'
    end

    def redirect_target(from, location)
      raise RequestError, 'bad_redirect' if location.to_s.strip.empty?

      URI.join(from, location.strip).to_s
    rescue URI::Error
      raise RequestError, 'bad_redirect'
    end

    def page_from(url, response)
      raise RequestError, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)
      raise RequestError, 'not_html' unless response['Content-Type'].to_s.match?(HTML_TYPES)

      Page.new(url: url, body: utf8(response.body.to_s, response['Content-Type']))
    end

    # The body as valid UTF-8: read in the charset the server named, with
    # any byte that doesn't fit replaced.
    def utf8(body, content_type)
      charset = content_type.to_s[/charset=["']?([\w-]+)/i, 1]
      text = body.dup.force_encoding(known_encoding(charset))
      text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: '?')
    end

    def known_encoding(name)
      Encoding.find(name.to_s)
    rescue ArgumentError
      Encoding::UTF_8
    end

    def request(url)
      uri = checked_uri(url)
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                                          open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
        http.request(build_request(uri)) { |response| read_capped(response) }
      end
    rescue RequestError
      raise
    rescue StandardError
      raise RequestError, 'network_error'
    end

    # The most bytes of a body kept; ImageFetcher raises it.
    def max_bytes = MAX_BYTES

    # Reads at most max_bytes of the body, so a huge file can't fill memory.
    def read_capped(response)
      body = +''
      response.read_body do |chunk|
        body << chunk
        break if body.bytesize >= max_bytes
      end
      response.instance_variable_set(:@body, body.byteslice(0, max_bytes))
      response.instance_variable_set(:@read, true)
    end

    def build_request(uri)
      request = Net::HTTP::Get.new(uri)
      request['User-Agent'] = @user_agent
      request['Accept'] = 'text/html,application/xhtml+xml'
      request
    end

    def checked_uri(url)
      uri = URI(url)
      allowed = %w[http https].include?(uri.scheme) && public_host?(uri.host)
      raise RequestError, 'blocked_address' unless allowed

      uri
    rescue URI::Error
      raise RequestError, 'bad_address'
    end

    def public_host?(host)
      return false if host.to_s.empty? || host.match?(PRIVATE_HOSTS)

      address = IPAddr.new(host.delete('[]'))
      !(address.private? || address.loopback? || address.link_local?)
    rescue IPAddr::InvalidAddressError
      true
    end
  end
end
