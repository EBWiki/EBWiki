# frozen_string_literal: true

module NewsSuggestions
  # Reads capital letters to tell a person's name from the words around it.
  #
  # Capitals only mean something in sentence-case text, where ordinary words
  # are lowercase. In a title-case headline ("Tamir Rice Shot In Cleveland")
  # nearly every word is capitalized, so these checks are skipped there.
  # All offsets are into Text.cased(text), which lines up with Text.fold(text).
  module LetterCase
    WORD = /\p{L}[\p{L}\p{M}'’]*/
    # A word this short is often capitalized in sentence case anyway ("I",
    # "TV", "Dr"), so it doesn't count toward the share of capitals.
    MIN_WORD_LENGTH = 4
    # Sentence case: fewer than 3 in 5 counted words start with a capital.
    MAX_CAPITAL_SHARE = Rational(3, 5)
    # Capitalized words that follow a person's name inside the name of
    # something about that person: "the Tamir Rice Foundation".
    NAMED_AFTER = %w[
      act avenue bill center centre foundation fund institute law memorial mural park plaza
      project scholarship square statue street way
    ].to_set.freeze
    # Capitalized words that stand before a place without being a person's
    # given name: "Western Washington", "Downtown Cleveland".
    PLACE_LEADERS = %w[
      across around central downtown east eastern greater metro north northeast northern
      northwest outside rural south southeast southern southwest suburban upstate west western
    ].to_set.freeze
    SPACES = /[\t\p{Zs}]+/

    module_function

    # Every word of the case's names and places, which are capitalized in any
    # style and so are left out when judging the text's style.
    def case_words(phrases)
      phrases.flat_map { |phrase| Text.normalize(phrase).split }.to_set
    end

    # A check that a name range is the front of a longer name. It is always
    # false outside sentence case, or when cased is nil.
    def longer_name_check(cased, ignore:)
      return ->(_range) { false } unless cased && sentence_case?(cased, ignore: ignore)

      ->(range) { name_continues?(cased, range.end) }
    end

    # Where a place word is someone's surname, as "Washington" in "beats
    # Anthony Washington", as ranges over Text.fold(text).
    def surname_places(text, place_names, case_words:)
      cased = Text.cased(text)
      return [] unless cased && sentence_case?(cased, ignore: case_words)

      folded = Text.fold(text)
      place_names.flat_map do |place|
        Mentions.place_spans(folded, place).select do |range|
          name_before?(cased, range.begin, allow: case_words)
        end
      end
    end

    # True when the text reads as ordinary sentences. Words listed in ignore
    # (the case's own names and places) are left out of the count, because
    # they are capitalized in any style.
    def sentence_case?(cased, ignore:)
      words = cased.scan(WORD).select { |word| word.length >= MIN_WORD_LENGTH }
                   .reject { |word| ignore.include?(word.downcase(:fold)) }
      return false if words.size < 2

      capitals = words.count { |word| word.match?(/\A\p{Lu}/) }
      Rational(capitals, words.size) < MAX_CAPITAL_SHARE
    end

    # True when a capitalized word follows the name with only spaces between,
    # as in "Tamir Rice Jones wins": the name goes on, so it is someone else.
    def name_continues?(cased, index)
      word = cased[index..][/\A#{SPACES}(\p{Lu}\p{Ll}[\p{L}\p{M}]*)/o, 1]
      !word.nil? && NAMED_AFTER.exclude?(word.downcase(:fold))
    end

    # True when a capitalized word stands right before the index with only
    # spaces between, as in "beats Anthony Washington": the place word there
    # is a surname. Words in allow, such as the case's city, don't count.
    def name_before?(cased, index, allow:)
      word = cased[...index][/(?<![\p{L}\p{M}])(\p{Lu}[\p{L}\p{M}]+)#{SPACES}\z/o, 1]
      return false unless word

      folded = word.downcase(:fold)
      PLACE_LEADERS.exclude?(folded) && allow.exclude?(folded)
    end
  end
end
