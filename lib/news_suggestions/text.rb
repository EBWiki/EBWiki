# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    module_function

    def normalize(value)
      value.to_s
           .unicode_normalize(:nfkd)
           .gsub(/\p{Mn}/, '')
           .downcase
           .gsub(/[^a-z0-9]+/, ' ')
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
