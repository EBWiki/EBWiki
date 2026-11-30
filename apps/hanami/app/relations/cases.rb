# frozen_string_literal: true

module EbWiki
  module Relations
    class Cases < EbWiki::DB::Relation
      schema :cases, infer: true do
        # Generated tsvector is not inferred. Search queries the column in SQL.
        attribute :tsv, Types::String.optional
      end
    end
  end
end
