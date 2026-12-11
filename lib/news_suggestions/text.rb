# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    EAST_ASIAN_CHARACTER = /\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Hangul}/

    module_function

    def normalize(value)
      text = value.to_s.encode(Encoding::UTF_8).unicode_normalize(:nfkd)
      text = text.gsub(/(\p{Latin})\p{M}+/, '\1').unicode_normalize(:nfc).downcase
      separate_words(text).gsub(/\s+/, ' ').strip
    end

    def separate_words(text)
      text.gsub(/[^\p{L}\p{M}\p{N}]+/, ' ')
          .gsub(/(\p{Latin})(?=[^\p{Latin}\s])/, '\1 ')
          .gsub(/(?<=[^\p{Latin}\s])(\p{Latin})/, ' \1')
          .gsub(/(#{EAST_ASIAN_CHARACTER})(?=#{EAST_ASIAN_CHARACTER})/o, '\1 ')
    end
    private_class_method :separate_words

    # True when every word of the phrase appears, in order and as whole
    # words, in the text.
    def phrase?(text, phrase)
      needle = normalize(phrase)
      return false if needle.empty?

      " #{normalize(text)} ".include?(" #{needle} ")
    end
  end
end
