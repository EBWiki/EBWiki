# frozen_string_literal: true

require 'uri'
require_relative 'person_name'

module FriendlyPhotos
  # Grades how sure we can be that a photo shows a given person, from the
  # words around the photo: its title, its description, its page address and,
  # when known, the opening text of the page it sits on.
  #
  # high:   first and last name, plus the incident year or the city or state
  # medium: first and last name only (a name alone is never a match)
  # low:    the full name isn't there
  class MatchConfidence
    LEVELS = %w[high medium low].freeze
    Grade = Struct.new(:level, :reason, keyword_init: true) do
      def high?
        level == 'high'
      end

      def rank
        LEVELS.length - LEVELS.index(level)
      end
    end

    NAME_MISSING = 'full name not found'
    NAME_ONLY = 'name only; date and place not confirmed'

    def initialize(person)
      @person = person
    end

    def grade(hit, context: nil)
      text = searchable_text(hit, context)
      return Grade.new(level: 'low', reason: NAME_MISSING) unless @person.name.found_in?(text)

      agreements = agreements_in(text)
      return Grade.new(level: 'medium', reason: NAME_ONLY) if agreements.empty?

      Grade.new(level: 'high', reason: "name and #{agreements.join(' and ')}")
    end

    private

    def agreements_in(text)
      words = PersonName.words(text)
      joined = " #{words.join(' ')} "
      found = []
      year = @person.date&.year
      found << "year #{year}" if year && words.include?(year.to_s)
      place = @person.places.find { |value| phrase_in?(joined, value) }
      found << "place #{place}" if place
      found
    end

    def phrase_in?(joined, value)
      phrase = PersonName.words(value).join(' ')
      !phrase.empty? && joined.include?(" #{phrase} ")
    end

    def searchable_text(hit, context)
      [hit.title, hit.description, decoded(hit.page_url), decoded(file_name(hit.image_url)),
       context]
        .compact.join(' ')
    end

    def file_name(url)
      url.to_s.split('/').last
    end

    def decoded(value)
      URI.decode_www_form_component(value.to_s.tr('_', ' '))
    rescue ArgumentError
      value.to_s
    end
  end
end
