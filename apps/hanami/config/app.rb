# frozen_string_literal: true

require "hanami"
require_relative "../lib/eb_wiki/database_guard"
require_relative "../lib/eb_wiki/error_reporter"
require_relative "../lib/eb_wiki/request_log"

module EbWiki
  class App < Hanami::App
    config.middleware.use EbWiki::RequestLog
    # "query" covers the search parameter and the SQL text. "email" covers addresses in params.
    config.logger.filters += %w[query email]
  end
end

EbWiki::DatabaseGuard.ensure_local!(ENV["DATABASE_URL"]) if Hanami.env?(:test)
EbWiki::ErrorReporter.install!
