# frozen_string_literal: true

module ShootingRecords
  # Normalizes a person's name so spelling noise does not hide a match. Latin
  # accents are removed, while letters and combining marks from other scripts
  # (such as Devanagari vowel signs) are kept so distinct names stay distinct.
  module Name
    SUFFIXES = %w[jr sr ii iii iv].freeze

    def self.normalize(name)
      text = name.to_s.unicode_normalize(:nfkd)
                 .gsub(/(?<=\p{Latin})\p{Mn}+/, '')
                 .unicode_normalize(:nfc)
                 .downcase
      words = text.gsub(/[^\p{L}\p{M}\p{N}]+/, ' ').split
                  .select { |word| word.match?(/[\p{L}\p{N}]/) }
      words.reject { |word| SUFFIXES.include?(word) }.join(' ')
    end
  end
end
