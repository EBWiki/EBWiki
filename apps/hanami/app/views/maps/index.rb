# frozen_string_literal: true

module EbWiki
  module Views
    module Maps
      class Index < EbWiki::View
        expose :locations, :locations_json
      end
    end
  end
end
