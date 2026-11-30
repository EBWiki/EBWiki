# frozen_string_literal: true

# Wires up Postgres full-text search for the Case model via pg_search,
# backed by the weighted generated `tsv` column (see
# 20261130020000_reweight_cases_tsv_for_search).
module CaseSearchable
  extend ActiveSupport::Concern

  included do
    include PgSearch::Model

    pg_search_scope :search_text,
                    against: :title,
                    ranked_by: ':tsearch + (0.5 * :trigram)',
                    order_within_rank: 'cases.date DESC, cases.id DESC',
                    using: {
                      tsearch: {
                        dictionary: 'english',
                        tsvector_column: 'tsv',
                        prefix: true
                      },
                      # Title-only fuzzy matching; weighted tsv covers body and city text.
                      trigram: {
                        word_similarity: true
                      }
                    }
  end
end
