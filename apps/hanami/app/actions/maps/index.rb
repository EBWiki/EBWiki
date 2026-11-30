# frozen_string_literal: true

module EbWiki
  module Actions
    module Maps
      class Index < EbWiki::Action
        include Deps["repos.case_repo"]

        def handle(_request, response)
          locations = case_repo.map_locations
          response.render(
            view,
            locations: locations,
            locations_json: Archive::Formatting.json_for_script(locations)
          )
        end
      end
    end
  end
end
