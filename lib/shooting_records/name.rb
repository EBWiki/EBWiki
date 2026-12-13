# frozen_string_literal: true

module ShootingRecords
  # Normalizes a person's name so spelling noise does not hide a match.
  module Name
    SUFFIXES = %w[jr sr ii iii iv].freeze

    def self.normalize(name)
      words = I18n.transliterate(name.to_s).downcase.gsub(/[^a-z\s-]/, ' ').tr('-', ' ').split
      words.reject { |word| SUFFIXES.include?(word) }.join(' ')
    end
  end
end
