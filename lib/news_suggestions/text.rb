# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    WORD_SEPARATOR = /[^\p{L}\p{M}\p{N}]+/u.source
    HYPHEN = '[\\-‐‑]'
    WORD_CHAR = '[\p{L}\p{M}\p{N}]'
    LATIN_WORD_CHAR = '[\p{Latin}\p{M}\p{N}]'

    module_function

    # Valid UTF-8, whatever encoding or broken bytes a source sent. Bytes
    # that cannot be read become spaces.
    def utf8(value)
      value.to_s.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: ' ')
           .scrub(' ')
    end

    def normalize(value)
      separate_words(fold(value)).gsub(/\s+/, ' ').strip
    end

    def normalize_phrases(values)
      values.map { |value| normalize(value) }.reject(&:empty?).uniq
    end

    # Lowercase text without Latin accents. Punctuation stays, so offsets into
    # it can mark where a name is mentioned.
    def fold(value)
      text = utf8(value).unicode_normalize(:nfkd)
      text.gsub(/(\p{Latin})\p{M}+/, '\1').unicode_normalize(:nfc).downcase
    end

    def separate_words(text)
      text.gsub(/[^\p{L}\p{M}\p{N}]+/, ' ')
          .gsub(/(\p{Latin})(?=[^\p{Latin}\s])/, '\1 ')
          .gsub(/(?<=[^\p{Latin}\s])(\p{Latin})/, ' \1')
    end
    private_class_method :separate_words

    # True when every word of the phrase appears, in order and as whole
    # words, in the text.
    def phrase?(text, phrase)
      needle = normalize(phrase)
      return false if needle.empty?

      " #{normalize(text)} ".include?(" #{needle} ")
    end

    # Where each name is mentioned as a person, as [name, range] pairs over
    # fold(text). An occurrence is not a personal mention when it is part of a
    # hyphenated name ("Tamir Rice-Jones"), part of a "City, State" place
    # ("Gary, Indiana"), or the start of a longer place phrase written as one
    # ("John Day Police Department").
    def personal_mentions(text, names, places:, city:, state:)
      folded = fold(text)
      place_ranges = city_state_ranges(folded, city, state)
      names.flat_map do |name|
        phrase = normalize(name)
        occurrences(folded, phrase).filter_map do |range|
          next if place_ranges.any? { |place| range.begin < place.end && place.begin < range.end }
          next if continues_into_place?(folded, range.end, phrase, places)

          [name, range]
        end
      end
    end

    # The pieces of fold(text) outside the given ranges, so words on either
    # side of a removed name are never joined.
    def outside(text, ranges)
      folded = fold(text)
      parts = []
      cursor = 0
      ranges.sort_by(&:begin).each do |range|
        parts << folded[cursor...range.begin] if range.begin > cursor
        cursor = [cursor, range.end].max
      end
      parts << folded[cursor..]
    end

    def occurrences(folded, phrase)
      words = words_source(phrase)
      return [] if words.empty?

      first = edge_char(phrase[0])
      last = edge_char(phrase[-1])
      pattern = Regexp.new(
        "(?<!#{first})(?<!#{first}#{HYPHEN})#{words}(?!#{last})(?!#{HYPHEN}#{last})"
      )
      ranges = []
      folded.scan(pattern) { ranges << Range.new(*Regexp.last_match.offset(0), true) }
      ranges
    end
    private_class_method :occurrences

    # Latin words end at a change of script, as in normalize.
    def edge_char(char)
      char.match?(/\p{Latin}/) ? LATIN_WORD_CHAR : WORD_CHAR
    end
    private_class_method :edge_char

    # Only an explicit comma makes "City, State": "Gary Indiana" can be a
    # person, while "Gary, Indiana" is a place.
    def city_state_ranges(folded, city, state)
      city_words = words_source(normalize(city))
      state_words = words_source(normalize(state))
      return [] if city_words.empty? || state_words.empty?

      pattern = Regexp.new("(?<!#{WORD_CHAR})#{city_words}\\s*,\\s*#{state_words}(?!#{WORD_CHAR})")
      ranges = []
      folded.scan(pattern) { ranges << Range.new(*Regexp.last_match.offset(0), true) }
      ranges
    end
    private_class_method :city_state_ranges

    # A punctuation break ends the name, so "José León, Police Department" is
    # still a personal mention.
    def continues_into_place?(folded, finish, phrase, places)
      rest = folded[finish..]
      places.any? do |place|
        next false unless place.start_with?("#{phrase} ")

        tail = words_source(place.delete_prefix("#{phrase} "))
        rest.match?(Regexp.new("\\A\\s+#{tail}(?!#{WORD_CHAR})"))
      end
    end
    private_class_method :continues_into_place?

    def words_source(normalized_phrase)
      normalized_phrase.split.map { |word| Regexp.escape(word) }.join(WORD_SEPARATOR)
    end
    private_class_method :words_source
  end
end
