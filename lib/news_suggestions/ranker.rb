# frozen_string_literal: true

module NewsSuggestions
  # Turns a source's candidates for one case into a short, ranked list of
  # suggestions. It drops articles the case already links, merges duplicate
  # addresses, and keeps only full-name matches with corroborating context.
  class Ranker
    Suggestion = Data.define(:candidate, :points, :reasons)

    DEFAULT_MIN_POINTS = 50
    DEFAULT_LIMIT = 3

    def initialize(scorer: Scorer.new, min_points: DEFAULT_MIN_POINTS, limit: DEFAULT_LIMIT)
      @scorer = scorer
      @min_points = min_points
      @limit = limit
    end

    def call(profile, candidates)
      suggestions = candidates.reject { |candidate| profile.already_linked?(candidate.url) }
                              .filter_map { |candidate| suggestion(profile, candidate) }
      rank(suggestions).uniq { |suggestion| suggestion.candidate.url_key }.first(@limit)
    end

    private

    # Highest score first; on a tie, the newer article first.
    def rank(suggestions)
      suggestions.sort_by do |s|
        [-s.points, -(s.candidate.published_on&.jd || 0), s.candidate.url]
      end
    end

    def suggestion(profile, candidate)
      result = @scorer.call(profile, candidate)
      return unless result.name_match? && result.context_match && result.points >= @min_points

      Suggestion.new(candidate: candidate, points: result.points, reasons: result.reasons)
    end
  end
end
