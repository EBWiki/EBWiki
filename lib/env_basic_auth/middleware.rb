# frozen_string_literal: true

require 'rack/auth/basic'
require 'rack/request'
require_relative 'settings'
require_relative 'credential_check'
require_relative 'request_host'

module EnvBasicAuth
  # Rack middleware that asks for HTTP Basic auth when Settings say so.
  #
  # A plain-HTTP request is sent to HTTPS first, so the browser never sends the
  # password unencrypted, even where Rails does not force HTTPS. Behind a proxy
  # that ends TLS, Rack reads the original scheme from X-Forwarded-Proto, as
  # ActionDispatch::SSL does. The redirect keeps the request's own Host header
  # and ignores X-Forwarded-Host, so a forwarded header cannot send the visitor
  # to another site.
  #
  # An answer given to a signed-in visitor is marked private, so a CDN or proxy
  # cache in front of the app does not hand it to the next visitor unasked.
  class Middleware
    SAFE_METHODS = %w[GET HEAD].freeze
    # Cache-Control directives that speak to shared caches, plus private itself,
    # which is put back without a field list.
    SHARED_CACHE_DIRECTIVES = /\A(?:public|private|s-maxage|proxy-revalidate)\b/i

    def initialize(app, settings: Settings.from_env)
      @app = app
      @settings = settings
      @check = CredentialCheck.new(username: settings.username, password: settings.password)
    end

    def call(env)
      return @app.call(env) unless @settings.enabled?

      request = Rack::Request.new(env)
      return @app.call(env) if @settings.exempt?(request.path_info, request.request_method)
      return redirect_to_https(request) unless request.ssl?
      return unauthorized(request) unless @settings.credentials_configured? && authorized?(env)

      status, headers, body = @app.call(env)
      [status, private_caching(headers), body]
    end

    private

    # Keeps max-age and the like, so the visitor's own browser still caches.
    def private_caching(headers)
      headers = headers.dup
      headers['cache-control'] = ['private', *take_browser_directives(headers)].join(', ')
      headers
    end

    # Removes the cache headers and returns the directives meant for the browser.
    # Names are matched without case: the file server sends them as the
    # environment configuration spells them.
    def take_browser_directives(headers)
      names = headers.keys.select { |name| name.casecmp?('cache-control') }
      values = names.flat_map { |name| Array(headers.delete(name)) }
      directives = values.join(',').split(',').map(&:strip)
      directives.reject { |part| part.empty? || part.match?(SHARED_CACHE_DIRECTIVES) }
    end

    def authorized?(env)
      auth = Rack::Auth::Basic::Request.new(env)
      return false unless auth.provided? && auth.basic?

      username, password = auth.credentials
      @check.match?(username, password)
    end

    # 301 for GET and HEAD, 308 otherwise so the method and body are kept,
    # matching ActionDispatch::SSL under Rails 8.1 defaults.
    def redirect_to_https(request)
      host = RequestHost.for(request.env)
      return bad_request(request) unless host

      status = SAFE_METHODS.include?(request.request_method) ? 301 : 308
      headers = { 'content-type' => 'text/plain', 'location' => "https://#{host}#{request.fullpath}" }
      [status, headers, body_for(request, 'Use HTTPS')]
    end

    # No usable Host header, so there is nowhere safe to redirect to.
    def bad_request(request)
      [400, { 'content-type' => 'text/plain' }, body_for(request, 'Bad Request')]
    end

    def unauthorized(request)
      headers = {
        'content-type' => 'text/plain',
        'www-authenticate' => %(Basic realm="#{@settings.realm}"),
        'cache-control' => 'no-store'
      }
      [401, headers, body_for(request, 'Unauthorized')]
    end

    # A response to HEAD carries no body.
    def body_for(request, text)
      request.head? ? [] : [text]
    end
  end
end
