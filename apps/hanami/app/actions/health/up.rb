# frozen_string_literal: true

require "json"

module EbWiki
  module Actions
    module Health
      class Up < EbWiki::Action
        def handle(_request, response)
          response.format = :json
          response.body = JSON.generate({status: "ok"})
        end
      end
    end
  end
end
