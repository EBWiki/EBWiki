# frozen_string_literal: true

module NewsSuggestions
  # Scores how likely an article is about a case, from 0 to 100, and says why.
  #
  # A full-name match is required for a high score, because a wrong-person
  # match is the costliest mistake on EBWiki. Place, agency and date only add
  # to a name match. An article dated before the incident loses points.
  class Scorer
    Result = Data.define(:points, :reasons, :context_match) do
      def name_match?
        reasons.any? { |reason| reason.start_with?('full name') }
      end
    end

    WEIGHTS = {
      name_in_title: 40, name_in_snippet: 30, surname_only: 10, city: 15,
      state: 5, agency: 15, after_incident: 10, before_incident: -30
    }.freeze
    RECENT_DAYS = 365
    # Dates a day or two early are usually time zones or data entry, not an
    # older story, so they get neither the bonus nor the penalty.
    DATE_GRACE_DAYS = 2

    def call(profile, candidate)
      reasons = []
      name_score = name_points(profile, candidate, reasons)
      context_score = place_points(profile, candidate, reasons)
      points = name_score + context_score + date_points(profile, candidate, reasons)
      Result.new(points: points.clamp(0, 100), reasons: reasons,
                 context_match: context_score.positive?)
    end

    private

    def text(candidate)
      "#{candidate.title} #{candidate.snippet}"
    end

    def name_points(profile, candidate, reasons)
      if (name = profile.names.find { |n| Text.phrase?(candidate.title, n) })
        reasons << "full name in title: #{name}"
        WEIGHTS[:name_in_title]
      elsif (name = profile.names.find { |n| Text.phrase?(candidate.snippet, n) })
        reasons << "full name in text: #{name}"
        WEIGHTS[:name_in_snippet]
      else
        surname_points(profile, candidate, reasons)
      end
    end

    def surname_points(profile, candidate, reasons)
      surnames = profile.names.map { |n| n.split.last.to_s }
      surname = surnames.find { |s| s.length > 2 && Text.phrase?(text(candidate), s) }
      return 0 unless surname

      reasons << "surname only: #{surname}"
      WEIGHTS[:surname_only]
    end

    def place_points(profile, candidate, reasons)
      places = { city: profile.city, state: profile.state_name }
      places.sum { |kind, place| match_points(kind, place, candidate, reasons) } +
        agency_points(profile, candidate, reasons)
    end

    def agency_points(profile, candidate, reasons)
      agency = profile.agency_names.find { |a| Text.phrase?(text(candidate), a) }
      agency ? match_points(:agency, agency, candidate, reasons) : 0
    end

    def match_points(kind, value, candidate, reasons)
      return 0 unless Text.phrase?(text(candidate), value)

      reasons << "#{kind}: #{value}"
      WEIGHTS[kind]
    end

    def date_points(profile, candidate, reasons)
      return 0 unless profile.incident_date && candidate.published_on

      days = (candidate.published_on - profile.incident_date).to_i
      return 0 if days > RECENT_DAYS || days.between?(-DATE_GRACE_DAYS, -1)

      if days.negative?
        reasons << "published #{-days} days before the incident"
        WEIGHTS[:before_incident]
      else
        reasons << "published #{days} days after the incident"
        WEIGHTS[:after_incident]
      end
    end
  end
end
