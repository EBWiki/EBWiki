# frozen_string_literal: true

class StagingUserScrub
  # Verifies that the active database connection matches the expected staging
  # PostgreSQL server host, database name, and optional port before any scrub
  # writes occur. Checking host as well as database name prevents a scrub from
  # writing to a production server that happens to share the same database name.
  module TargetGuard
    EXPECTED_DB_ENV = 'STAGING_EXPECTED_POSTGRES_DB'
    EXPECTED_HOST_ENV = 'STAGING_EXPECTED_POSTGRES_HOST'
    EXPECTED_PORT_ENV = 'STAGING_EXPECTED_POSTGRES_PORT'

    module_function

    def verify!(connection:)
      target = active_target(connection)
      return if matches?(target)

      raise RefusedError, refusal_message(target)
    end

    def active_target(connection)
      {
        host: active_host(connection),
        db: connection.current_database.to_s.strip,
        port: active_port(connection)
      }
    end

    def matches?(target)
      db_matches?(target[:db]) &&
        host_matches?(target[:host]) &&
        port_matches?(target[:port])
    end

    def db_matches?(current_db)
      expected = ENV.fetch(EXPECTED_DB_ENV, nil).to_s.strip
      expected.present? && current_db == expected
    end

    def host_matches?(current_host)
      expected = ENV.fetch(EXPECTED_HOST_ENV, nil).to_s.strip.downcase
      expected.present? && current_host == expected
    end

    def port_matches?(current_port)
      expected = ENV.fetch(EXPECTED_PORT_ENV, nil).to_s.strip
      expected.blank? || current_port == expected
    end

    def active_host(connection)
      raw = raw_connection_for(connection)
      host = (raw.host if raw.respond_to?(:host)).presence || connection.pool.db_config.host
      host.to_s.strip.downcase
    end

    def active_port(connection)
      raw = raw_connection_for(connection)
      port = (raw.port if raw.respond_to?(:port)).presence ||
             connection.pool.db_config.configuration_hash[:port]
      port.to_s.strip
    end

    def raw_connection_for(connection)
      connection.respond_to?(:raw_connection) ? connection.raw_connection : nil
    end

    def refusal_message(target)
      host = target[:host].presence || 'unknown'
      db = target[:db].presence || 'unknown'
      "Refusing to scrub: #{EXPECTED_HOST_ENV}/#{EXPECTED_DB_ENV} " \
        'is unset or does not match the active staging database ' \
        "(#{host}/#{db})"
    end
  end
end
