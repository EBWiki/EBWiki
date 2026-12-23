# frozen_string_literal: true

module NewsSuggestions
  # Finds "City, State" places, so a person who shares a town's name is not
  # matched inside the town's name.
  #
  # Only an explicit comma makes "City, State": "Gary Indiana" can be a
  # person, while "Gary, Indiana" and "Gary, IN" are places. A postal code must
  # be in capitals, so "John Day, or his brother" stays a person.
  module CityState
    WORD_SEPARATOR = /[^\p{L}\p{M}\p{N}]+/u.source

    module_function

    # Ranges over folded, which is Text.fold(text). cased is Text.cased(text),
    # or nil, in which case postal codes can't be checked and are skipped.
    def ranges(folded, cased, city, state)
      city_words = words_source(Text.normalize(city))
      state_words = words_source(Text.normalize(state))
      return [] if city_words.empty? || state_words.empty?

      ranges_of(folded, pattern(city_words, state_words)) +
        postal_ranges(folded, cased, city_words, STATE_CODES[Text.normalize(state)])
    end

    def postal_ranges(folded, cased, city_words, code)
      return [] unless cased && code

      ranges_of(folded, pattern(city_words, code.downcase))
        .select { |range| cased[(range.end - code.length)...range.end] == code }
    end
    private_class_method :postal_ranges

    def pattern(city_words, state_words)
      word = Mentions::WORD_CHAR
      Regexp.new("(?<!#{word})#{city_words}\\s*,\\s*#{state_words}(?!#{word})")
    end
    private_class_method :pattern

    def words_source(normalized_phrase)
      normalized_phrase.split.map { |word| Regexp.escape(word) }.join(WORD_SEPARATOR)
    end
    private_class_method :words_source

    def ranges_of(folded, regexp)
      ranges = []
      folded.scan(regexp) { ranges << Range.new(*Regexp.last_match.offset(0), true) }
      ranges
    end
    private_class_method :ranges_of
  end
end
