# frozen_string_literal: true

require 'forwardable'

module FriendlyPhotos
  # A person's name reduced to comparable words: lower case, accents and
  # punctuation dropped, and generational suffixes (Jr., III) left out.
  class PersonName
    extend Forwardable

    SUFFIXES = %w[jr sr ii iii iv v].freeze

    attr_reader :display, :tokens

    def initialize(display)
      @display = display.to_s.split.join(' ')
      @tokens = PersonName.all_words(@display).reject { |token| SUFFIXES.include?(token) }
    end

    def key
      tokens.join(' ')
    end

    def last
      tokens.length > 1 ? tokens.last : nil
    end

    def_delegators :tokens, :first, :empty?

    # Most words allowed between the first and last name (a middle name and
    # an initial), so "Jane A. Doe" matches but a list of names does not.
    MAX_GAP = 2

    # Marks that start another person's name in a title or caption.
    NAME_BREAK = %r{[,;&|/]|\band\b}i

    # True when the first name is followed by the last name in text, with at
    # most MAX_GAP words between them and no mark from NAME_BREAK.
    def found_in?(text)
      return false if first.nil? || last.nil?

      text.split(NAME_BREAK).any? do |part|
        words = PersonName.words(part)
        words.each_index.any? { |index| words[index] == first && last_follows?(words, index) }
      end
    end

    def self.words(text)
      new(text).tokens
    end

    # Every word of text in comparable form, suffixes included. Accents come off
    # Latin letters only. In scripts such as Devanagari the marks tell one name
    # from another.
    def self.all_words(text)
      text.to_s.unicode_normalize(:nfkd).gsub(/(?<=\p{Latin})\p{Mn}+/, '').downcase
          .gsub(/['’]/, '').gsub(/[^\p{L}\p{M}\p{N}]+/, ' ').split
    end

    private

    def last_follows?(words, index)
      words[(index + 1), MAX_GAP + 1].to_a.include?(last)
    end
  end
end
