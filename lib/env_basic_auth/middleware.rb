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
  class Middleware
    SAFE_METHODS = %w[GET HEAD].freeze

    def initialize(app, settings: Settings.from_env)
      @app = app
      @settings = settings
      @check = CredentialCheck.new(username: settings.username, password: settings.password)
    end

    def call(env)
      return @app.call(env) unless @settings.enabled?

      request = Rack::Request.new(env)
      return @app.call(env) if @settings.exempt?(request.path_info)
      return redirect_to_https(request) unless request.ssl?
      return unauthorized(request) unless @settings.credentials_configured? && authorized?(env)

      @app.call(env)
    end

    private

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
        'www-authenticate' => %(Basic realm="#{@settings.realm.delete('"')}"),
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
