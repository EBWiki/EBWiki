# frozen_string_literal: true

module NewsSuggestions
  # Normalizes text so names and places match whole words, regardless of
  # case, accents or punctuation.
  module Text
    module_function

    # Valid UTF-8, whatever encoding or broken bytes a source sent. Bytes
    # that cannot be read become spaces. Binary input is read as UTF-8.
    def utf8(value)
      text = value.to_s
      if [Encoding::UTF_8, Encoding::BINARY].include?(text.encoding)
        text.dup.force_encoding(Encoding::UTF_8).scrub(' ')
      else
        text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace, replace: ' ').scrub(' ')
      end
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
      unaccented(value).downcase(:fold)
    end

    # fold(value) with its letter case kept, so offsets into fold(value)
    # point at the same characters. Nil when case folding changes the length
    # (as "ß" to "ss" does), because the offsets would no longer line up.
    def cased(value)
      text = unaccented(value)
      text if text.length == text.downcase(:fold).length
    end

    def unaccented(value)
      text = utf8(value).unicode_normalize(:nfkd).tr('ʼ‘’', "'")
      text.gsub(/(\p{Latin})\p{M}+/, '\1').unicode_normalize(:nfc)
    end
    private_class_method :unaccented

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
  end
end
