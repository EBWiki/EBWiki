# frozen_string_literal: true

module NewsSuggestions
  # Finds where a case's names are mentioned as a person, as opposed to
  # inside a longer name or a place that shares the words.
  module Mentions
    WORD_SEPARATOR = /[^\p{L}\p{M}\p{N}]+/u.source
    HYPHEN = '[\\-‐‑]'
    APOSTROPHE = "['’]"
    WORD_CHAR = '[\p{L}\p{M}\p{N}]'
    LATIN_WORD_CHAR = '[\p{Latin}\p{M}\p{N}]'
    SPACE = '[\t\p{Zs}]'
    # What may stand between two words of one name: spaces, a hyphen, an
    # apostrophe, quotation marks or a middle dot, but not a sentence break
    # or a comma.
    NAME_JOINER = "(?:#{SPACE}*[\\-‐‑'’\"“”·・]#{SPACE}*|#{SPACE}+)".freeze
    # After an initial, as in "J.R. Smith" or "John F. Kennedy".
    INITIAL_JOINER = "(?:\\.#{SPACE}*|#{NAME_JOINER})".freeze
    # What may stand between two words of one place written as a whole, as
    # in "St. Louis Police Department" or "John Day-Police Department".
    ABBREVIATION = '(?<=\bst|\bmt|\bft|\bdr|\bdept|\bno)\.'
    PLACE_JOINER = "(?:(?:#{ABBREVIATION})?#{SPACE}+|#{SPACE}*[\\-‐‑'’&/]#{SPACE}*)".freeze

    module_function

    # Where each name is mentioned as a person, as [name, range] pairs over
    # Text.fold(text). An occurrence is not a personal mention when it is part
    # of a longer name ("Tamir Rice-Jones", "Shaun O'Neil Smith"), part of a
    # "City, State" place ("Gary, Indiana"), or inside a longer place written
    # as one ("Historic John Day Police Department").
    def personal(text, names, places:, city:, state:)
      folded = Text.fold(text)
      city_states = city_state_ranges(folded, city, state)
      city_states.concat(locations(folded, city))
      place_spans = places.flat_map { |place| place_ranges(folded, place) }
      names.flat_map do |name|
        occurrences(folded, Text.normalize(name))
          .reject { |range| place?(range, city_states, place_spans) }
          .map { |range| [name, range] }
      end
    end

    def locations(folded, city)
      place_ranges(folded, Text.normalize(city)).select do |range|
        folded[...range.begin].match?(/\b(?:in|near|outside|around|through|within|into)\s+\z/)
      end
    end
    private_class_method :locations

    def place_phrase?(folded, name)
      place_ranges(folded, Text.normalize(name)).any?
    end

    def place?(range, city_states, place_spans)
      city_states.any? { |place| range.begin < place.end && place.begin < range.end } ||
        place_spans.any? { |place| inside_longer?(range, place) }
    end
    private_class_method :place?

    # "Neil Smith" is not in "O'Neil Smith", but "Tamir Rice's family" still
    # names Tamir Rice.
    def occurrences(folded, phrase)
      words = name_source(phrase)
      return [] if words.empty?

      first = edge_char(phrase[0])
      last = edge_char(phrase[-1])
      before = "(?<!#{first})(?<!#{first}#{HYPHEN})(?<!#{first}#{APOSTROPHE})"
      after = "(?!#{last})(?!#{HYPHEN}#{last})(?!#{APOSTROPHE}(?!s(?!#{WORD_CHAR}))#{WORD_CHAR})"
      ranges_of(folded, Regexp.new("#{before}#{words}#{after}"))
    end
    private_class_method :occurrences

    # Name words joined only by what can stand inside one name.
    def name_source(normalized_phrase)
      *rest, last = normalized_phrase.split
      return '' unless last

      joined = rest.map do |word|
        Regexp.escape(word) + (word.length == 1 ? INITIAL_JOINER : NAME_JOINER)
      end
      joined.join + Regexp.escape(last)
    end
    private_class_method :name_source

    # Latin words end at a change of script, as in Text.normalize.
    def edge_char(char)
      char.match?(/\p{Latin}/) ? LATIN_WORD_CHAR : WORD_CHAR
    end
    private_class_method :edge_char

    # Where a place is written as a whole.
    def place_ranges(folded, place)
      # Normalization splits "73rd" into "73 rd". Allow the original boundary.
      joiner = "(?:#{PLACE_JOINER}|(?<=\\d)(?=\\p{Latin})|(?<=\\p{Latin})(?=\\d))"
      words = place.split.map { |word| Regexp.escape(word) }.join(joiner)
      return [] if words.empty?

      ranges_of(folded, Regexp.new("(?<!#{WORD_CHAR})#{words}(?!#{WORD_CHAR})"))
    end
    private_class_method :place_ranges

    def inside_longer?(range, place)
      place.begin <= range.begin && range.end <= place.end && place.size > range.size
    end
    private_class_method :inside_longer?

    # Only an explicit comma makes "City, State": "Gary Indiana" can be a
    # person, while "Gary, Indiana" is a place.
    def city_state_ranges(folded, city, state)
      city_words = words_source(Text.normalize(city))
      state_words = words_source(Text.normalize(state))
      return [] if city_words.empty? || state_words.empty?

      ranges_of(folded,
                Regexp.new("(?<!#{WORD_CHAR})#{city_words}\\s*,\\s*#{state_words}(?!#{WORD_CHAR})"))
    end
    private_class_method :city_state_ranges

    def words_source(normalized_phrase)
      normalized_phrase.split.map { |word| Regexp.escape(word) }.join(WORD_SEPARATOR)
    end
    private_class_method :words_source

    def ranges_of(folded, pattern)
      ranges = []
      folded.scan(pattern) { ranges << Range.new(*Regexp.last_match.offset(0), true) }
      ranges
    end
    private_class_method :ranges_of
  end
end
