# frozen_string_literal: true

class StagingUserScrub
  # Verifies that the active database connection matches the expected staging
  # PostgreSQL server host, exact database name, and optional port before any
  # scrub writes occur. Checking the live connected endpoint and refusing
  # unverified address overrides prevents a scrub from writing to a production
  # server that happens to share the same database name.
  module TargetGuard
    EXPECTED_DB_ENV = 'STAGING_EXPECTED_POSTGRES_DB'
    EXPECTED_HOST_ENV = 'STAGING_EXPECTED_POSTGRES_HOST'
    EXPECTED_PORT_ENV = 'STAGING_EXPECTED_POSTGRES_PORT'
    HOSTADDR_ENV = 'PGHOSTADDR'
    SERVICE_ENV = 'PGSERVICE'

    module_function

    def verify!(connection:)
      target = active_target(connection)
      return if matches?(target)

      raise RefusedError, refusal_message(target)
    end

    def active_target(connection)
      db = connection.current_database.to_s
      {
        host: active_host(connection),
        override: address_override(connection),
        db: db,
        port: active_port(connection)
      }
    end

    def matches?(target)
      target[:override].blank? &&
        !socket_host?(target[:host]) &&
        db_matches?(target[:db]) &&
        host_matches?(target[:host]) &&
        port_matches?(target[:port])
    end

    def db_matches?(current_db)
      expected = ENV.fetch(EXPECTED_DB_ENV, nil).to_s
      expected.present? && current_db == expected
    end

    def host_matches?(current_host)
      expected = ENV.fetch(EXPECTED_HOST_ENV, nil).to_s.strip.downcase
      expected.present? && current_host == expected
    end

    # Staging connects over the network. A Unix socket host is a file path, where
    # letter case matters, so it is refused outright.
    def socket_host?(current_host)
      current_host.to_s.start_with?('/', '@')
    end

    def port_matches?(current_port)
      expected = ENV.fetch(EXPECTED_PORT_ENV, nil).to_s.strip
      expected.blank? || current_port == expected
    end

    def active_host(connection)
      raw = raw_connection_for(connection)
      host = raw.host if raw.respond_to?(:host)
      host.to_s.strip.downcase
    end

    def active_port(connection)
      raw = raw_connection_for(connection)
      port = raw.port if raw.respond_to?(:port)
      port.to_s.strip
    end

    # conninfo's hostaddr is not checked: ruby-pg fills it in itself after it
    # resolves the host name, so it is set on ordinary connections. Known limit:
    # a PGHOSTADDR that was set when the connection opened and then cleared in
    # the same process is not seen.
    def address_override(connection)
      raw = raw_connection_for(connection)
      conninfo = (raw.conninfo_hash if raw.respond_to?(:conninfo_hash)) || {}
      config = config_hash_for(connection)
      [config[:hostaddr], config['hostaddr'], ENV.fetch(HOSTADDR_ENV, nil),
       conninfo[:service], conninfo['service'], config[:service], config['service'],
       ENV.fetch(SERVICE_ENV, nil)].find(&:present?).to_s.strip
    end

    def raw_connection_for(connection)
      connection.respond_to?(:raw_connection) ? connection.raw_connection : nil
    end

    def config_hash_for(connection)
      return {} unless connection.respond_to?(:pool) && connection.pool.respond_to?(:db_config)

      connection.pool.db_config.configuration_hash || {}
    end

    def refusal_message(target)
      return override_message(target[:override]) if target[:override].present?
      return socket_message(target[:host]) if socket_host?(target[:host])

      mismatch_message(target)
    end

    def override_message(override)
      'Refusing to scrub: unverified PostgreSQL address override ' \
        "(#{override}) is active"
    end

    def socket_message(host)
      'Refusing to scrub: the database connection uses a Unix socket ' \
        "(#{host}); staging must connect over the network"
    end

    def mismatch_message(target)
      host = target[:host].presence || 'unknown'
      port = target[:port].presence || 'unknown'
      db = target[:db].presence || 'unknown'
      "Refusing to scrub: #{EXPECTED_HOST_ENV}/#{EXPECTED_DB_ENV} is unset, " \
        "or they or #{EXPECTED_PORT_ENV} do not match the active staging database " \
        "(#{host}:#{port}/#{db})"
    end
  end
end
