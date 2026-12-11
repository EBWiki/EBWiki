# frozen_string_literal: true

require "uri"

module EbWiki
  # Stops test runs and schema loads from touching a hosted or Rails database.
  class DatabaseGuard
    class RemoteDatabaseError < StandardError; end

    LOCAL_HOSTS = %w[localhost 127.0.0.1 ::1].freeze
    SCHEMA_DATABASES = %w[ebwiki_hanami ebwiki_hanami_test].freeze

    def self.ensure_local!(url)
      host = parts(url).fetch(:host)
      return if host.nil? || LOCAL_HOSTS.include?(host)

      raise RemoteDatabaseError, "Refusing non-local database host #{host}"
    end

    def self.ensure_schema_target!(url)
      ensure_local!(url)
      database = parts(url).fetch(:database)
      return if SCHEMA_DATABASES.include?(database)

      raise RemoteDatabaseError, "Refusing to change database #{database}"
    end

    def self.parts(url)
      parsed = URI.parse(url.to_s.strip.sub(/\Apostgres(?:ql)?:/i, "http:"))
      database = parsed.path.to_s.delete_prefix("/").split("?", 2).first.to_s
      raise RemoteDatabaseError, "Database URL is missing a database name" if database.empty?

      {host: parsed.host, database: database}
    rescue URI::InvalidURIError
      raise RemoteDatabaseError, "Database URL could not be read"
    end
  end
end
