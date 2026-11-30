# frozen_string_literal: true

module EbWiki
  module Views
    module Cases
      class Index < EbWiki::View
        expose :cases, :total_cases, :total_pages, :page, :recently_updated, :list_path
      end
    end
  end
end
