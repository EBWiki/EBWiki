# frozen_string_literal: true

require "open3"
require_relative "database_guard"

module EbWiki
  # Loads the preview table subset. It will only touch the two local Hanami databases.
  class SchemaLoad
    DROP_SQL = {
      "ebwiki_hanami" => "DROP DATABASE IF EXISTS ebwiki_hanami WITH (FORCE)",
      "ebwiki_hanami_test" => "DROP DATABASE IF EXISTS ebwiki_hanami_test WITH (FORCE)"
    }.freeze
    CREATE_SQL = {
      "ebwiki_hanami" => "CREATE DATABASE ebwiki_hanami",
      "ebwiki_hanami_test" => "CREATE DATABASE ebwiki_hanami_test"
    }.freeze

    def self.call(url, runner: method(:psql))
      DatabaseGuard.ensure_schema_target!(url)
      runner.call(url, schema_path)
    end

    def self.recreate!(url, runner: method(:psql_statement))
      DatabaseGuard.ensure_schema_target!(url)
      database = DatabaseGuard.parts(url).fetch(:database)
      maintenance = maintenance_url(url)
      runner.call(maintenance, DROP_SQL.fetch(database))
      runner.call(maintenance, CREATE_SQL.fetch(database))
      call(url)
    end

    def self.schema_path
      File.expand_path("../../db/archive_schema.sql", __dir__)
    end

    def self.maintenance_url(url)
      parsed = URI.parse(url.to_s.strip.sub(/\Apostgres(?:ql)?:/i, "http:"))
      parsed.path = "/postgres"
      parsed.to_s.sub(/\Ahttp:/, "postgres:")
    end

    def self.psql(url, path)
      _stdout, stderr, status = Open3.capture3("psql", url, "-v", "ON_ERROR_STOP=1", "-q", "-f", path)
      return if status.success?

      raise "Archive schema load failed (exit #{status.exitstatus}): #{redact(stderr, url)}"
    end

    def self.psql_statement(url, sql)
      _stdout, stderr, status = Open3.capture3("psql", url, "-v", "ON_ERROR_STOP=1", "-q", "-c", sql)
      return if status.success?

      raise "Archive database command failed (exit #{status.exitstatus}): #{redact(stderr, url)}"
    end

    def self.redact(text, url)
      cleaned = text.to_s.gsub(url, "[database]")
      userinfo = URI.parse(url.to_s.sub(/\Apostgres(?:ql)?:/i, "http:")).userinfo
      cleaned = cleaned.gsub(userinfo, "[redacted]") if userinfo && !userinfo.empty?
      cleaned.byteslice(0, 500)
    rescue URI::InvalidURIError
      cleaned.byteslice(0, 500)
    end
  end
end
