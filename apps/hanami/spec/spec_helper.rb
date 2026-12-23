# frozen_string_literal: true

ENV["HANAMI_ENV"] = "test"
ENV.delete("SENTRY_DSN")

require "pathname"

SPEC_ROOT = Pathname(__dir__).realpath.freeze
APP_ROOT = SPEC_ROOT.join("..")

Dir.chdir(APP_ROOT) do
  require "dotenv"
  Dotenv.load(".env")
  require_relative "../lib/eb_wiki/schema_load"
  require "hanami/db/testing"

  test_url = Hanami::DB::Testing.database_url(ENV.fetch("DATABASE_URL"))
  EbWiki::SchemaLoad.recreate!(test_url)
end

require "hanami/prepare"

SPEC_ROOT.glob("support/**/*.rb").each { |file| require file }
