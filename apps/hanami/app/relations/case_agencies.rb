# frozen_string_literal: true

module EbWiki
  module Relations
    class CaseAgencies < EbWiki::DB::Relation
      schema :case_agencies, infer: true
    end
  end
end
