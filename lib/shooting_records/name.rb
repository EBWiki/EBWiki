# frozen_string_literal: true

module ShootingRecords
  # Normalizes a person's name so spelling noise does not hide a match. Accents are
  # removed, but letters from any script are kept, so names in different scripts
  # stay distinct.
  module Name
    SUFFIXES = %w[jr sr ii iii iv].freeze

    def self.normalize(name)
      text = name.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, '').downcase
      words = text.gsub(/[^\p{L}\p{N}]+/, ' ').split
      words.reject { |word| SUFFIXES.include?(word) }.join(' ')
    end
  end
end
