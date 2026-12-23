# frozen_string_literal: true

module EbWiki
  module Actions
    module Cases
      class Index < EbWiki::Action
        include Deps["repos.case_repo"]

        def handle(request, response)
          page = request.params[:page]
          response.render(
            view,
            cases: case_repo.homepage(page: page),
            total_cases: case_repo.total_count,
            total_pages: case_repo.total_pages,
            page: case_repo.page_number(page),
            recently_updated: case_repo.recently_updated,
            list_path: (request.path == "/cases") ? "/cases" : "/"
          )
        end
      end
    end
  end
end
