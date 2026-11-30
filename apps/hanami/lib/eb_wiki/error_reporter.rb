# frozen_string_literal: true

require_relative "structured_logger"

module EbWiki
  # Sends exceptions to Sentry when SENTRY_DSN is set. With no key, it does nothing.
  class ErrorReporter
    def self.install!(env: ENV)
      dsn = env["SENTRY_DSN"].to_s.strip
      return false if dsn.empty?

      require "sentry-ruby"
      Sentry.init do |config|
        config.dsn = dsn
        config.environment = env.fetch("HANAMI_ENV", "development")
        config.send_default_pii = false
        config.traces_sample_rate = 0.0
        config.breadcrumbs_logger = []
      end
      true
    end

    def self.capture(exception, env: ENV, client: nil)
      return false if env["SENTRY_DSN"].to_s.strip.empty?

      reporter = client || Sentry
      reporter.capture_exception(exception)
      true
    rescue => reporter_error
      StructuredLogger.error(
        event: "error_reporter_failed",
        error_class: reporter_error.class.name,
        original_error_class: exception.class.name
      )
      false
    end
  end
end
