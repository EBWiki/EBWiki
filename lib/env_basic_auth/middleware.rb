# frozen_string_literal: true

require 'rack/auth/basic'
require 'rack/request'
require_relative 'settings'
require_relative 'credential_check'

module EnvBasicAuth
  # Rack middleware that asks for HTTP Basic auth when Settings say so.
  #
  # A plain-HTTP request is sent to HTTPS first, so the browser never sends the
  # password unencrypted, even where Rails does not force HTTPS. Behind a proxy
  # that ends TLS, Rack reads the original scheme from X-Forwarded-Proto.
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
      return redirect_to_https(request) unless request.ssl? || @settings.allow_http?
      return unauthorized unless @settings.credentials_configured? && authorized?(env)

      @app.call(env)
    end

    private

    def authorized?(env)
      auth = Rack::Auth::Basic::Request.new(env)
      return false unless auth.provided? && auth.basic?

      username, password = auth.credentials
      @check.match?(username, password)
    end

    # 301 for GET and HEAD, 307 otherwise so the method and body are kept,
    # matching ActionDispatch::SSL.
    def redirect_to_https(request)
      status = SAFE_METHODS.include?(request.request_method) ? 301 : 307
      [
        status,
        {
          'content-type' => 'text/plain',
          'location' => "https://#{request.host}#{request.fullpath}"
        },
        ['Use HTTPS']
      ]
    end

    def unauthorized
      [
        401,
        {
          'content-type' => 'text/plain',
          'www-authenticate' => %(Basic realm="#{@settings.realm.delete('"')}"),
          'cache-control' => 'no-store'
        },
        ['Unauthorized']
      ]
    end
  end
end
