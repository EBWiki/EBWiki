# frozen_string_literal: true

# Wires up Postgres full-text search for the Case model via pg_search,
# backed by the weighted generated `tsv` column (see
# 20261130020000_reweight_cases_tsv_for_search).
module CaseSearchable
  extend ActiveSupport::Concern

  included do
    include PgSearch::Model

    pg_search_scope :search_text,
                    against: %i[title blurb overview city summary],
                    using: {
                      tsearch: {
                        dictionary: 'english',
                        tsvector_column: 'tsv',
                        prefix: true
                      },
                      trigram: {
                        word_similarity: true,
                        threshold: 0.3
                      }
                    }
  end
end
