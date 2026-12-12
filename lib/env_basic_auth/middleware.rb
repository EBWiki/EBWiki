# frozen_string_literal: true

require 'rack/auth/basic'
require 'rack/request'
require_relative 'settings'
require_relative 'credential_check'

module EnvBasicAuth
  # Rack middleware that asks for HTTP Basic auth when Settings say so.
  class Middleware
    def initialize(app, settings: Settings.from_env)
      @app = app
      @settings = settings
      @check = CredentialCheck.new(username: settings.username, password: settings.password)
    end

    def call(env)
      return @app.call(env) unless @settings.enabled?
      return @app.call(env) if @settings.exempt?(Rack::Request.new(env).path_info)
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
