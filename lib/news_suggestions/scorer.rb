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
      fields = mentions_by_field(profile, candidate)
      name_score = name_points(profile, candidate, fields, reasons)
      context_score = place_points(profile, fields, reasons)
      points = name_score + context_score + date_points(profile, candidate, reasons)
      Result.new(points: points.clamp(0, 100), reasons: reasons,
                 context_match: context_score.positive?)
    end

    private

    # Each field with its personal name mentions. Name and context scoring
    # both read these, so one occurrence is never both a person and a place.
    def mentions_by_field(profile, candidate)
      places = Text.normalize_phrases([profile.city, profile.state_name, *profile.agency_names])
      place_names = { places: places, city: profile.city, state: profile.state_name }
      [candidate.title, candidate.snippet].map do |text|
        [text, Mentions.personal(text, profile.names, **place_names)]
      end
    end

    def name_points(profile, candidate, fields, reasons)
      title_name, snippet_name = fields.map { |_, mentions| mentions.first&.first }
      if title_name
        reasons << "full name in title: #{title_name}"
        WEIGHTS[:name_in_title]
      elsif snippet_name
        reasons << "full name in text: #{snippet_name}"
        WEIGHTS[:name_in_snippet]
      else
        surname_points(profile, candidate, reasons)
      end
    end

    def surname_points(profile, candidate, reasons)
      surnames = profile.names.map { |n| n.split.last.to_s }
      fields = [candidate.title, candidate.snippet]
      surname = surnames.find { |n| n.length > 2 && fields.any? { |text| Text.phrase?(text, n) } }
      return 0 unless surname

      reasons << "surname only: #{surname}"
      WEIGHTS[:surname_only]
    end

    # A personal mention is not also place evidence. Splitting each field
    # separately also keeps words apart across names and field boundaries.
    # A city or state word used as someone's surname ("beats Anthony
    # Washington") is not place evidence either. Agencies keep the plain
    # context, so "Says Washington State Patrol" still names the agency.
    def place_points(profile, fields, reasons)
      context = context_parts(fields)
      agency = profile.agency_names.find do |name|
        context.any? { |part| Mentions.place_phrase?(part, name) }
      end
      where = context_parts(fields, surnames_of: profile)
      match_points(:city, profile.city, where, reasons) +
        match_points(:state, profile.state_name, where, reasons) +
        match_points(:agency, agency, context, reasons)
    end

    def context_parts(fields, surnames_of: nil)
      fields.flat_map do |text, mentions|
        ranges = mentions.map(&:last)
        ranges += surname_places(text, surnames_of) if surnames_of
        Text.outside(text, ranges)
      end
    end

    def surname_places(text, profile)
      places = [profile.city, profile.state_name]
      words = LetterCase.case_words(profile.names + places + profile.agency_names)
      LetterCase.surname_places(text, places, case_words: words)
    end

    def match_points(kind, value, context, reasons)
      return 0 unless context.any? { |part| Mentions.place_phrase?(part, value) }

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
