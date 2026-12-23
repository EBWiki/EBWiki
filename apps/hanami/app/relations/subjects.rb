# frozen_string_literal: true

module EbWiki
  module Relations
    class Subjects < EbWiki::DB::Relation
      schema :subjects, infer: true
    end
  end
end
