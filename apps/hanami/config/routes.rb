# frozen_string_literal: true

module EbWiki
  class Routes < Hanami::Routes
    root to: "cases.index"

    get "/cases", to: "cases.index"
    get "/cases/:id", to: "cases.show"
    get "/search", to: "search.show"
    get "/maps", to: "maps.index"
    get "/up", to: "health.up"
    get "/health", to: "health.show"
  end
end
