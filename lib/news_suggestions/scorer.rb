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
      places = Text.normalize_phrases([profile.city, profile.state_name, *profile.agency_names])
      name_score = name_points(profile, candidate, places, reasons)
      context_score = place_points(profile, candidate, places, reasons)
      points = name_score + context_score + date_points(profile, candidate, reasons)
      Result.new(points: points.clamp(0, 100), reasons: reasons,
                 context_match: context_score.positive?)
    end

    private

    def name_points(profile, candidate, places, reasons)
      if (name = matching_name(candidate.title, profile, places))
        reasons << "full name in title: #{name}"
        WEIGHTS[:name_in_title]
      elsif (name = matching_name(candidate.snippet, profile, places))
        reasons << "full name in text: #{name}"
        WEIGHTS[:name_in_snippet]
      else
        surname_points(profile, candidate, reasons)
      end
    end

    # A "City, State" mention is a place, so a person who shares the city's
    # name must be mentioned separately.
    def matching_name(text, profile, places)
      text = Text.without_city_state(text, profile.city, profile.state_name)
      field = Text.normalize(text)
      profile.names.find do |name|
        phrase = Text.normalize(name)
        next unless Text.standalone_phrase?(text, phrase)

        field.match?(name_pattern(phrase, places)) ||
          (Text.phrase?(text, name) && Text.phrase_followed_by_punctuation?(text, phrase))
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

    def place_points(profile, candidate, protected_phrases, reasons)
      context = separate_context(candidate, profile.names, protected_phrases)
      agency = profile.agency_names.find { |name| context.any? { |part| Text.phrase?(part, name) } }
      places = { city: profile.city, state: profile.state_name, agency: agency }
      places.sum { |kind, place| match_points(kind, place, context, reasons) }
    end

    # A name occurrence is not also place evidence. Splitting each field
    # separately also keeps words apart across names and field boundaries.
    def separate_context(candidate, names, places)
      patterns = Text.normalize_phrases(names).sort_by { -it.size }.map { name_pattern(it, places) }
      overlapping_names = /(?=(#{Regexp.union(patterns)}))/
      [candidate.title, candidate.snippet].flat_map do |field|
        context_outside_names(Text.normalize(field), overlapping_names)
      end
    end

    def context_outside_names(field, overlapping_names)
      parts = []
      cursor = 0
      field.scan(overlapping_names) do
        match = Regexp.last_match
        start, finish = match.offset(1)
        parts << field[cursor...start] if start > cursor
        cursor = [cursor, finish].max
      end
      parts << field[cursor..]
    end

    def name_pattern(phrase, protected_phrases)
      continuations = protected_phrases.filter_map do |place|
        next unless place.start_with?("#{phrase} ")

        Regexp.escape(place[(phrase.length + 1)..])
      end
      tail = '(?!\S)'
      tail = "(?!\\s+(?:#{continuations.join('|')})\\b)#{tail}" if continuations.any?
      /(?<!\S)#{Regexp.escape(phrase)}#{tail}/
    end

    def match_points(kind, value, context, reasons)
      return 0 unless context.any? { |part| Text.phrase?(part, value) }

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
