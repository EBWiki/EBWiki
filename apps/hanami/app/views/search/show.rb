# frozen_string_literal: true

module EbWiki
  module Views
    module Search
      class Show < EbWiki::View
        expose :query, :results, :notice, :page, :total_pages
      end
    end
  end
end
