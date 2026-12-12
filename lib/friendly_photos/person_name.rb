# frozen_string_literal: true

module FriendlyPhotos
  # A person's name reduced to comparable words: lower case, accents and
  # punctuation dropped, and generational suffixes (Jr., III) left out.
  class PersonName
    SUFFIXES = %w[jr sr ii iii iv v].freeze

    attr_reader :display, :tokens

    def initialize(display)
      @display = display.to_s.split.join(' ')
      @tokens = normalize(@display).split.reject { |token| SUFFIXES.include?(token) }
    end

    def key
      tokens.join(' ')
    end

    def first
      tokens.first
    end

    def last
      tokens.length > 1 ? tokens.last : nil
    end

    def empty?
      tokens.empty?
    end

    # True when the first and last name both appear as whole words in text.
    def found_in?(text)
      return false if first.nil? || last.nil?

      words = PersonName.words(text)
      words.include?(first) && words.include?(last)
    end

    def self.words(text)
      new(text).tokens
    end

    private

    def normalize(value)
      value.unicode_normalize(:nfkd).gsub(/\p{Mn}/, '').downcase
           .gsub(/['’]/, '').gsub(/[^a-z0-9]+/, ' ').strip
    end
  end
end
