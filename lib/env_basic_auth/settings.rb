# frozen_string_literal: true

module EnvBasicAuth
  # Immutable view of the Basic auth configuration read from the environment.
  class Settings
    TRUE_VALUES = %w[1 true yes on].freeze
    DEFAULT_PREFIX = 'BASIC_AUTH'
    DEFAULT_REALM = 'EBWiki'
    DEFAULT_EXEMPT_PATHS = ['/up'].freeze

    attr_reader :username, :password, :realm, :exempt_paths

    def self.from_env(env = ENV, prefix: DEFAULT_PREFIX)
      new(
        enabled: true_value?(env["#{prefix}_ENABLED"]),
        username: env.fetch("#{prefix}_USERNAME", nil),
        password: env.fetch("#{prefix}_PASSWORD", nil),
        realm: env.fetch("#{prefix}_REALM", nil),
        allow_http: true_value?(env["#{prefix}_ALLOW_HTTP"])
      )
    end

    def self.true_value?(value)
      TRUE_VALUES.include?(value.to_s.strip.downcase)
    end

    def self.disabled
      new(enabled: false)
    end

    def initialize(enabled:, username: nil, password: nil, realm: nil, # rubocop:disable Metrics/ParameterLists
                   exempt_paths: DEFAULT_EXEMPT_PATHS, allow_http: false)
      @enabled = enabled ? true : false
      @allow_http = allow_http ? true : false
      @username = username.to_s
      @password = password.to_s
      @realm = realm.to_s.strip.empty? ? DEFAULT_REALM : realm.to_s
      @exempt_paths = Array(exempt_paths).map(&:to_s).freeze
      freeze
    end

    def enabled?
      @enabled
    end

    # Plain-HTTP requests are sent to HTTPS before any login is asked for,
    # unless this is set (for local development without TLS).
    def allow_http?
      @allow_http
    end

    def credentials_configured?
      !username.strip.empty? && !password.strip.empty?
    end

    def exempt?(path)
      exempt_paths.include?(path.to_s)
    end
  end
end
