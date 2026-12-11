# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    module_function

    def normalize(value)
      value.to_s
           .encode(Encoding::UTF_8)
           .unicode_normalize(:nfkd)
           .gsub(/(\p{Latin})\p{M}+/, '\1')
           .unicode_normalize(:nfc)
           .downcase
           .gsub(/[^\p{L}\p{M}\p{N}]+/, ' ')
           .gsub(/(\p{Latin})(?=[^\p{Latin}\s])/, '\1 ')
           .gsub(/(?<=[^\p{Latin}\s])(\p{Latin})/, ' \1')
           .gsub(
             /(\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Hangul})(?=\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Hangul})/,
             '\1 '
           )
           .gsub(/\s+/, ' ')
           .strip
    end

    # True when every word of the phrase appears, in order and as whole
    # words, in the text.
    def phrase?(text, phrase)
      needle = normalize(phrase)
      return false if needle.empty?

      " #{normalize(text)} ".include?(" #{needle} ")
    end
  end
end
