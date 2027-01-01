# frozen_string_literal: true

module EnvBasicAuth
  # Immutable view of the Basic auth configuration read from the environment.
  class Settings
    TRUE_VALUES = %w[1 true yes on].freeze
    DEFAULT_PREFIX = 'BASIC_AUTH'
    DEFAULT_REALM = 'EBWiki'
    # Would break the quoted realm in the 401's header.
    UNSAFE_REALM_CHARACTERS = /[[:cntrl:]"\\]/
    DEFAULT_EXEMPT_PATHS = ['/up'].freeze
    # Only these methods skip auth on exempt paths (platform health probes).
    HEALTH_CHECK_METHODS = %w[GET HEAD].freeze

    attr_reader :username, :password, :realm, :exempt_paths

    def self.from_env(env = ENV, prefix: DEFAULT_PREFIX)
      new(
        enabled: true_value?(env["#{prefix}_ENABLED"]),
        username: env.fetch("#{prefix}_USERNAME", nil),
        password: env.fetch("#{prefix}_PASSWORD", nil),
        realm: env.fetch("#{prefix}_REALM", nil)
      )
    end

    def self.true_value?(value)
      TRUE_VALUES.include?(value.to_s.strip.downcase)
    end

    def self.disabled
      new(enabled: false)
    end

    def initialize(enabled:, username: nil, password: nil, realm: nil,
                   exempt_paths: DEFAULT_EXEMPT_PATHS)
      @enabled = enabled ? true : false
      @username = username.to_s
      @password = password.to_s
      @realm = clean_realm(realm)
      @exempt_paths = Array(exempt_paths).map(&:to_s).freeze
      freeze
    end

    def enabled?
      @enabled
    end

    def credentials_configured?
      !username.strip.empty? && !password.strip.empty?
    end

    def exempt?(path, request_method)
      exempt_paths.include?(path.to_s) &&
        HEALTH_CHECK_METHODS.include?(request_method.to_s.upcase)
    end

    private

    def clean_realm(value)
      realm = value.to_s.scrub('').gsub(UNSAFE_REALM_CHARACTERS, '')
      realm.strip.empty? ? DEFAULT_REALM : realm
    end
  end
end
