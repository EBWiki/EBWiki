# frozen_string_literal: true

module EbWiki
  module Actions
    module Cases
      class Show < EbWiki::Action
        include Deps["repos.case_repo"]

        def handle(request, response)
          page = case_repo.find(request.params[:id])
          halt 404, "That case is not in the archive." unless page

          response.render(view, this_case: page)
        end
      end
    end
  end
end
