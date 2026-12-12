# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    WORD_SEPARATOR = /[^\p{L}\p{M}\p{N}]+/u.source
    HYPHENS = "\\-\u2010\u2011"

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

    def fold(value)
      text = utf8(value).unicode_normalize(:nfkd)
      text.gsub(/(\p{Latin})\p{M}+/, '\1').unicode_normalize(:nfc).downcase
    end
    private_class_method :fold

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

    # A punctuation break can distinguish a name from a longer agency phrase.
    def phrase_followed_by_punctuation?(text, normalized_phrase)
      return false if normalized_phrase.empty?

      separator = /[^\p{L}\p{M}\p{N}]+/u.source
      words = normalized_phrase.split.map { |word| Regexp.escape(word) }.join(separator)
      left_edge = /(?<![\p{L}\p{M}\p{N}])/u.source
      punctuation_break = /(?![-.]\p{L})(?=\s*[^\s\p{L}\p{M}\p{N}])/u.source
      pattern = Regexp.new("#{left_edge}#{words}#{punctuation_break}".encode(Encoding::UTF_8))
      fold(text).match?(pattern)
    end

    # True when the phrase appears at least once on its own, not as the start
    # or end of a hyphenated name: "Tamir Rice-Jones" is not "Tamir Rice".
    def standalone_phrase?(text, normalized_phrase)
      words = words_source(normalized_phrase)
      return false if words.empty?

      hyphen = "[#{HYPHENS}]"
      pattern = "(?<![\\p{L}\\p{N}]#{hyphen})#{words}(?!#{hyphen}[\\p{L}\\p{N}])"
      fold(text).match?(Regexp.new(pattern))
    end

    # Blanks out "City, State" mentions, which name a place even when a
    # person shares the city's name. Returns the text unchanged otherwise.
    def without_city_state(text, city, state)
      city_words = words_source(normalize(city))
      state_words = words_source(normalize(state))
      return text if city_words.empty? || state_words.empty?

      edge = '[\p{L}\p{M}\p{N}]'
      pattern = "(?<!#{edge})#{city_words}#{WORD_SEPARATOR}#{state_words}(?!#{edge})"
      fold(text).gsub(Regexp.new(pattern), ' ')
    end

    def words_source(normalized_phrase)
      normalized_phrase.split.map { |word| Regexp.escape(word) }.join(WORD_SEPARATOR)
    end
    private_class_method :words_source
  end
end
