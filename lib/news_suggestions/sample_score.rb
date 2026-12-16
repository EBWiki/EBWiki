# frozen_string_literal: true

module NewsSuggestions
  # Scores the labeled staging sample that decides whether suggestions are
  # good enough to show editors. The rule is written down here, before any
  # sample runs, so a result cannot move it.
  #
  # Each Entry is one case: its Fetcher report, the suggestions the Ranker
  # showed (top 3), and an editor's judgment of each shown address, true for
  # relevant and false for not. Only cases whose search fully answered count
  # toward the relevant share, and the run is ready only when enough of the
  # sample answered and enough suggestions were judged. A run where most
  # searches were throttled therefore cannot pass on a handful of good hits.
  # A case may show at most the Ranker's top 3, each article once (compared
  # by its UrlKey, as the Ranker does), so an extra or repeated suggestion
  # cannot raise the share.
  class SampleScore
    MIN_CASES = 20
    MIN_RELEVANT_SHARE = Rational(4, 5)
    MIN_ANSWERED_SHARE = Rational(9, 10)
    MIN_JUDGED = 20
    MAX_SHOWN = Ranker::DEFAULT_LIMIT

    Entry = Data.define(:case_id, :report, :suggestions, :judgments) do
      def answered? = report.complete?
      def no_results? = answered? && suggestions.empty?
      def throttled? = report.throttled.any?
      def failed? = report.failed.any?
      def urls = suggestions.map { |suggestion| suggestion.candidate.url }
      def unjudged = urls.reject { |url| judgments.key?(url) }
      def relevant = urls.count { |url| judgments[url] == true }
      def over_limit? = suggestions.size > MAX_SHOWN
      def url_keys = suggestions.map { |suggestion| suggestion.candidate.url_key }
      def repeated? = url_keys.uniq.size < url_keys.size
    end

    Result = Data.define(:cases, :answered, :no_results, :throttled, :failed,
                         :shown, :relevant, :unjudged, :problems) do
      def ready? = problems.empty?
      def relevant_share = shown.zero? ? nil : Rational(relevant, shown)
    end

    def call(entries)
      counts = case_counts(entries).merge(suggestion_counts(entries.select(&:answered?)))
      Result.new(**counts, problems: problems(entries, counts))
    end

    private

    def case_counts(entries)
      { cases: entries.size, answered: entries.count(&:answered?),
        no_results: entries.count(&:no_results?), throttled: entries.count(&:throttled?),
        failed: entries.count(&:failed?) }
    end

    def suggestion_counts(answered)
      { shown: answered.sum { |entry| entry.urls.size }, relevant: answered.sum(&:relevant),
        unjudged: answered.sum { |entry| entry.unjudged.size } }
    end

    def problems(entries, counts)
      [sample_problem(entries), *shown_problems(entries), answered_problem(counts),
       judged_problem(counts), relevance_problem(counts)].compact
    end

    def sample_problem(entries)
      repeated = entries.map(&:case_id).tally.select { |_id, n| n > 1 }.keys
      return "case #{repeated.join(', ')} appears more than once" if repeated.any?

      "the sample has #{entries.size} cases; it needs #{MIN_CASES}" if entries.size < MIN_CASES
    end

    def shown_problems(entries)
      over = entries.select(&:over_limit?).map(&:case_id)
      repeated = entries.select(&:repeated?).map(&:case_id)
      [("case #{over.join(', ')} shows more than #{MAX_SHOWN} suggestions" if over.any?),
       ("case #{repeated.join(', ')} shows the same article more than once" if repeated.any?)]
    end

    def answered_problem(counts)
      cases = counts[:cases]
      return if cases.positive? && Rational(counts[:answered], cases) >= MIN_ANSWERED_SHARE

      "only #{counts[:answered]} of #{counts[:cases]} searches fully answered; " \
        "at least #{percent(MIN_ANSWERED_SHARE)} must"
    end

    def judged_problem(counts)
      unjudged = counts[:unjudged]
      return "shown suggestions with no judgment: #{unjudged}" if unjudged.positive?

      judged = counts[:shown]
      "#{judged} suggestions were judged; it needs at least #{MIN_JUDGED}" if judged < MIN_JUDGED
    end

    def relevance_problem(counts)
      return if counts[:shown].zero?

      share = Rational(counts[:relevant], counts[:shown])
      return if share >= MIN_RELEVANT_SHARE

      "#{counts[:relevant]} of #{counts[:shown]} suggestions were relevant (#{percent(share)}); " \
        "it needs #{percent(MIN_RELEVANT_SHARE)}"
    end

    def percent(share) = "#{(share * 100).round}%"
  end
end
