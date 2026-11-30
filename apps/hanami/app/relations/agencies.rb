# frozen_string_literal: true

module EbWiki
  module Relations
    class Agencies < EbWiki::DB::Relation
      schema :agencies, infer: true
    end
  end
end
