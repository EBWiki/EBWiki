# frozen_string_literal: true

require "timeout"
require_relative "structured_logger"

module EbWiki
  # Readiness payload for GET /health. Failure text stays out of the response.
  class Readiness
    TIMEOUT_SEC = 2

    def self.call(checks: nil)
      new(checks: checks || {"postgres" => PostgresCheck.new}).call
    end

    def initialize(checks:)
      @checks = checks
    end

    def call
      results = @checks.transform_values(&:call)
      status = (results.values.all? { |entry| entry[:status] == "ok" }) ? "ok" : "down"
      {status: status, checks: results}
    end

    class PostgresCheck
      def initialize(connection: nil)
        @connection = connection
      end

      def call
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        Timeout.timeout(Readiness::TIMEOUT_SEC) { connection["SELECT 1"].to_a }
        {status: "ok", latency_ms: elapsed_ms(started)}
      rescue => error
        StructuredLogger.error(
          event: "readiness_check_failed",
          check: "postgres",
          error_class: error.class.name
        )
        {status: "down", latency_ms: elapsed_ms(started)}
      end

      private

      def connection
        @connection || Hanami.app["db.gateway"].connection
      end

      def elapsed_ms(started)
        ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
      end
    end
  end
end
