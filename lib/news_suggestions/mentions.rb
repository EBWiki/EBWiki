# frozen_string_literal: true

module NewsSuggestions
  # Finds where a case's names are mentioned as a person, as opposed to
  # inside a longer name or a place that shares the words.
  module Mentions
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
    # Name words that are written with a period, as in "Mary St. John".
    NAME_ABBREVIATIONS = %w[st ste mt ft].freeze

    module_function

    # Where each name is mentioned as a person, as [name, range] pairs over
    # Text.fold(text). An occurrence is not a personal mention when it is part
    # of a longer name ("Tamir Rice-Jones", "Shaun O'Neil Smith", and in
    # sentence case "Tamir Rice Jones"), part of a "City, State" place ("Gary,
    # Indiana", "John Day, OR"), or inside a longer place written as one
    # ("Historic John Day Police Department").
    def personal(text, names, places:, city:, state:)
      folded = Text.fold(text)
      cased = Text.cased(text)
      in_place = place_check(folded, cased, places, city, state)
      longer = LetterCase.longer_name_check(cased, ignore: LetterCase.case_words(names + places))
      names.flat_map do |name|
        occurrences(folded, Text.normalize(name))
          .reject { |range| in_place.call(range) || longer.call(range) }
          .map { |range| [name, range] }
      end
    end

    # A check that a range lies in a "City, State" place, a place after "in",
    # or a longer place written as one.
    def place_check(folded, cased, places, city, state)
      city_states = CityState.ranges(folded, cased, city, state) + locations(folded, city)
      place_spans = places.flat_map { |place| place_ranges(folded, place) }
      ->(range) { place?(range, city_states, place_spans) }
    end
    private_class_method :place_check

    def locations(folded, city)
      place_ranges(folded, Text.normalize(city)).select do |range|
        folded[...range.begin].match?(/\b(?:in|near|outside|around|through|within|into)\s+\z/)
      end
    end
    private_class_method :locations

    def place_phrase?(folded, name)
      place_spans(folded, name).any?
    end

    # Where a place is written as a whole in Text.fold(text).
    def place_spans(folded, name)
      place_ranges(folded, Text.normalize(name))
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
        Regexp.escape(word) + (abbreviated?(word) ? INITIAL_JOINER : NAME_JOINER)
      end
      joined.join + Regexp.escape(last)
    end
    private_class_method :name_source

    def abbreviated?(word)
      word.length == 1 || NAME_ABBREVIATIONS.include?(word)
    end
    private_class_method :abbreviated?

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

    def ranges_of(folded, pattern)
      ranges = []
      folded.scan(pattern) { ranges << Range.new(*Regexp.last_match.offset(0), true) }
      ranges
    end
    private_class_method :ranges_of
  end
end
