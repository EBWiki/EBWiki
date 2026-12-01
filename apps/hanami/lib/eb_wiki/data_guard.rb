# frozen_string_literal: true

require "uri"

module EbWiki
  # Decides whether a step that replaces or seeds data may run against the
  # database in DATABASE_URL. Deploy scripts call it before restoring a dump or
  # seeding demo accounts, so a variable left set on a service can't wipe or
  # seed a database nobody named.
  class DataGuard
    class Refusal < StandardError; end

    LOCAL_ENVS = %w[development test].freeze

    def initialize(env: ENV)
      @env = env
    end

    def database_name
      path = URI.parse(@env.fetch("DATABASE_URL", "")).path.to_s.delete_prefix("/")
      raise Refusal, "DATABASE_URL has no database name" if path.empty?

      path
    rescue URI::InvalidURIError
      raise Refusal, "DATABASE_URL is not a valid URL"
    end

    def local?
      LOCAL_ENVS.include?(@env.fetch("HANAMI_ENV", "development")) || @env["CI"] == "true"
    end

    def restore_requested?
      @env["RESTORE_DUMP"] == "1"
    end

    # A restore runs pg_restore --clean, which drops and replaces tables.
    def confirm_restore!
      raise Refusal, "Refusing to restore: set RESTORE_DUMP=1" unless restore_requested?

      confirm!("CONFIRM_RESTORE_DATABASE", "restore")
    end

    def confirm_seed!
      return if local?

      confirm!("CONFIRM_SEED_DATABASE", "seed")
    end

    def seed_password
      password = @env["STAGING_SEED_PASSWORD"].to_s
      return password unless password.empty?
      return "password123" if local?

      raise Refusal, "Refusing to seed: STAGING_SEED_PASSWORD is not set"
    end

    private

    def confirm!(variable, action)
      name = database_name
      return if @env[variable] == name

      raise Refusal, "Refusing to #{action}: set #{variable}=#{name} to confirm the target database"
    end
  end
end
