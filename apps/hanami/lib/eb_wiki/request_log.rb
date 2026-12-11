# frozen_string_literal: true

require_relative "error_reporter"
require_relative "structured_logger"

module EbWiki
  # Request line for the Hanami process. The query string is never written.
  class RequestLog
    EMAIL = /[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i

    def initialize(app)
      @app = app
    end

    def call(env)
      started = monotonic
      status, headers, body = @app.call(env)
      log(env, status, started)
      [status, headers, body]
    rescue => error
      ErrorReporter.capture(error)
      log(env, 500, started, error.class.name)
      raise
    end

    private

    def log(env, status, started, error_class = nil)
      payload = {
        event: "request",
        method: env["REQUEST_METHOD"].to_s,
        path: safe_path(env["PATH_INFO"]),
        status: status,
        duration_ms: elapsed_ms(started)
      }
      payload[:error_class] = error_class if error_class
      StructuredLogger.info(payload)
    end

    def safe_path(path)
      path.to_s.split("?", 2).first.to_s.gsub(EMAIL, "[redacted]")
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def elapsed_ms(started)
      ((monotonic - started) * 1000).round
    end
  end
end
