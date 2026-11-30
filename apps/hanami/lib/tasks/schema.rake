# frozen_string_literal: true

require "dotenv"
require_relative "../eb_wiki/schema_load"

Dotenv.load(File.expand_path("../../.env", __dir__))

namespace :db do
  desc "Create the preview tables in the local Hanami database"
  task :load_schema do
    EbWiki::SchemaLoad.call(resolved_database_url)
  end

  desc "Drop and recreate the local Hanami database, then load the preview tables"
  task :recreate do
    EbWiki::SchemaLoad.recreate!(resolved_database_url)
  end
end

def resolved_database_url
  url = ENV.fetch("DATABASE_URL")
  return url unless ENV["HANAMI_ENV"] == "test"

  require "hanami/db/testing"
  Hanami::DB::Testing.database_url(url)
end
