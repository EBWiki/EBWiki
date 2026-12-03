# frozen_string_literal: true

require "json"
require_relative "../../../lib/eb_wiki/readiness"

module EbWiki
  module Actions
    module Health
      class Show < EbWiki::Action
        REVISION_ENV = %w[DEPLOY_REV RAILWAY_GIT_COMMIT_SHA].freeze
        REVISION_PATTERN = /\A[A-Za-z0-9._-]{1,64}\z/

        def handle(_request, response)
          payload = Readiness.call
          revision = deploy_revision
          payload[:deploy_rev] = revision if revision
          response.status = (payload[:status] == "ok") ? 200 : 503
          response.format = :json
          response.body = JSON.generate(payload)
        end

        private

        def deploy_revision
          value = REVISION_ENV.filter_map { |key|
            item = ENV[key].to_s.strip
            item.empty? ? nil : item
          }.first
          return if value.nil? || !REVISION_PATTERN.match?(value)

          value
        end
      end
    end
  end
end
