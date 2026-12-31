# frozen_string_literal: true

require_relative 'match_scorer'
require_relative 'match_context'

module MpvPhotoImport
  # Finds the EBWiki case(s) a Mapping Police Violence row most likely describes.
  class CaseMatcher
    # +candidates+ holds every [case, scorer] pair that is an equally strong match.
    # More than one auto-accept candidate means the match is ambiguous.
    Match = Struct.new(:candidates) do
      def case_record = candidates.first.first
      def scorer = candidates.first.last
      def ambiguous? = candidates.size > 1
    end

    def initialize(row)
      @row = row
    end

    def scorer_for(case_record)
      build_scorer(case_record)
    end

    def best_match
      exact = auto_accept_pairs
      return Match.new(exact) if exact.any?

      review_pair = best_pending_review_pair
      Match.new([review_pair]) if review_pair
    end

    private

    attr_reader :row

    def auto_accept_pairs
      scored_pairs.select { |_case_record, scorer| scorer.auto_accept? }
    end

    def pending_review_pairs
      scored_pairs.select { |_case_record, scorer| scorer.review? }
    end

    def best_pending_review_pair
      pending_review_pairs.min_by { |case_record, scorer| review_sort_key(case_record, scorer) }
    end

    def review_sort_key(case_record, scorer)
      detail = scorer.match_detail
      exact_matches = [detail[:exact_name], detail[:exact_date], detail[:exact_state]].count(true)

      [
        -exact_matches,
        detail[:exact_state] ? 0 : 1,
        date_gap_days(case_record),
        case_record.id
      ]
    end

    def date_gap_days(case_record)
      return Float::INFINITY unless row.date.present? && case_record.date.present?

      (row.date - case_record.date).abs.to_i
    end

    def scored_pairs
      @scored_pairs ||= candidate_cases.map do |case_record|
        [case_record, build_scorer(case_record)]
      end
    end

    def candidate_cases
      Case.includes(:state)
          .left_joins(:state)
          .where('cases.date = :date OR states.ansi_code = :state_code',
                 date: row.date, state_code: row.state_code)
          .order(:id)
    end

    def build_scorer(case_record)
      context = MatchContext.new(
        mpv_name: row.name,
        mpv_date: row.date,
        mpv_state_code: row.state_code,
        case_title: case_record.title,
        case_date: case_record.date,
        case_state_code: case_record.state&.ansi_code
      )
      MatchScorer.new(context)
    end
  end
end
