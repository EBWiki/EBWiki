# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    module_function

    def normalize(value)
      separate_words(fold(value)).gsub(/\s+/, ' ').strip
    end

    def normalize_phrases(values)
      values.map { |value| normalize(value) }.reject(&:empty?).uniq
    end

    def fold(value)
      text = value.to_s.encode(Encoding::UTF_8).unicode_normalize(:nfkd)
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
  end
end
