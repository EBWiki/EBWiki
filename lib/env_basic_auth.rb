# frozen_string_literal: true

require_relative 'env_basic_auth/settings'
require_relative 'env_basic_auth/credential_check'
require_relative 'env_basic_auth/request_host'
require_relative 'env_basic_auth/middleware'

# HTTP Basic auth that any deployment can switch on with environment variables,
# whatever its RAILS_ENV. It is off unless BASIC_AUTH_ENABLED is set to a true
# value, and it fails closed: once enabled, a missing username or password
# answers every request with 401 instead of letting it through.
#
#   BASIC_AUTH_ENABLED   true / 1 / yes / on to switch it on
#   BASIC_AUTH_USERNAME  the login name
#   BASIC_AUTH_PASSWORD  the password
#   BASIC_AUTH_REALM     optional, shown by the browser (default "EBWiki")
#
# The login sits just before Rack::Sendfile, which Rails always includes. That
# keeps it after ActionDispatch::SSL, so on a deployment with force_ssl a plain
# HTTP request is sent to HTTPS before any login is asked for, and the password
# never travels unencrypted. It also stays ahead of ActionDispatch::Static, so
# public files are behind the login too.
module EnvBasicAuth
  SKIPPED_RAILS_ENVS = %w[staging].freeze

  def self.middleware_options(env = ENV)
    { settings: Settings.from_env(env) }
  end

  # Adds the login to a Rails middleware configuration (config.middleware).
  # Staging is skipped: it has its own login (lib/staging_basic_auth.rb), and
  # two logins reading the same Authorization header with different passwords
  # would lock everyone out.
  def self.install(middleware_config, env = ENV, rails_env:)
    return if SKIPPED_RAILS_ENVS.include?(rails_env.to_s)

    middleware_config.insert_before ::Rack::Sendfile, Middleware, **middleware_options(env)
  end
end
