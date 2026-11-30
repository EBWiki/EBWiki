# frozen_string_literal: true

require_relative "../../../lib/eb_wiki/archive/search_query"

module EbWiki
  module Actions
    module Search
      class Show < EbWiki::Action
        include Deps["repos.case_repo"]

        def handle(request, response)
          query = Archive::SearchQuery.parse(request.params[:query])
          page = case_repo.page_number(request.params[:page])
          results = query.ok? ? case_repo.search(query.text, page: page) : []
          total_pages = query.ok? ? case_repo.search_pages(query.text) : 1
          response.render(
            view,
            query: query,
            results: results,
            notice: query.notice(results_empty: results.empty?),
            page: page,
            total_pages: total_pages
          )
        end
      end
    end
  end
end
