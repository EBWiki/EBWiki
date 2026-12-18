# frozen_string_literal: true

module EbWiki
  module Relations
    class States < EbWiki::DB::Relation
      schema :states, infer: true
    end
  end
end
