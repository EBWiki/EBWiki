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

    # Raised by +ensure_allowed!+ outside staging and production.
    class EnvironmentNotAllowedError < RuntimeError; end

    # Each method reads Rails.env itself, so no caller can supply a different name.
    def self.allowed?
      Rails.env.to_s == ALLOWED_ENVIRONMENT
    end

    def self.denied_message
      environment = Rails.env.to_s
      return DENIED_MESSAGE if environment == 'production'

      "#{DENIED_MESSAGE} (current environment: #{environment})"
    end

    def self.ensure_allowed!
      return if allowed?

      raise DENIED_MESSAGE.to_s if Rails.env.to_s == 'production'

      raise EnvironmentNotAllowedError, denied_message
    end
  end
end
