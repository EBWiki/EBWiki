# frozen_string_literal: true

module MpvPhotoImport
  # Decides whether the MPV photo import may run in a Rails environment.
  #
  # Only +staging+ is allowed. Production, development, test and any custom
  # environment are refused.
  #
  # This checks the Rails environment name, not the connected database. A
  # process started with RAILS_ENV=staging but a DATABASE_URL that points
  # somewhere else would pass. Confirm the target database before a run
  # (see the importer README).
  module EnvironmentGuard
    ALLOWED_ENVIRONMENT = 'staging'
    DENIED_MESSAGE = 'MPV photo import runs on staging only'

    # Raised by +ensure_allowed!+ when the environment is not staging.
    class EnvironmentNotAllowedError < StandardError; end

    def self.allowed?(environment = Rails.env)
      environment.to_s == ALLOWED_ENVIRONMENT
    end

    def self.denied_message(environment = Rails.env)
      "#{DENIED_MESSAGE} (current environment: #{environment})"
    end

    def self.ensure_allowed!(environment = Rails.env)
      return if allowed?(environment)

      raise EnvironmentNotAllowedError, denied_message(environment)
    end
  end
end
