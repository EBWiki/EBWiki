# frozen_string_literal: true

require 'uri'
require_relative 'person_name'

module FriendlyPhotos
  # Grades how sure we can be that a photo shows a given person.
  #
  # The full name (first name followed by last name) must be in the photo's
  # title, file name or page address; a name found only in a long description
  # proves nothing. The date, place and incident can come from the
  # description or the opening text of the page the photo sits on.
  #
  # high:   full name, plus the incident year or the city or state, plus words
  #         about a police encounter or a death
  # medium: full name, but not all of the above (a person must check it)
  # low:    no full name, or the file is a map, document or similar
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
    NOT_A_PORTRAIT = 'not a photo of a person'
    INCIDENT_WORDS = %w[
      police officer officers deputy deputies trooper sheriff custody shot shooting
      killed killing death died dies arrest arrested taser tased jail
    ].freeze
    NOT_A_PORTRAIT_WORDS = %w[
      map maps directory ballot petition census enumeration yearbook book page
      sheet atlas survey plat newspaper catalog catalogue pictorial
    ].freeze
    DOCUMENT_EXTENSIONS = %w[pdf djvu svg tif tiff].freeze

    def initialize(person)
      @person = person
    end

    def grade(hit, context: nil)
      return Grade.new(level: 'low', reason: NOT_A_PORTRAIT) unless portrait?(hit)
      unless @person.name.found_in?(identity_text(hit))
        return Grade.new(level: 'low', reason: NAME_MISSING)
      end

      text = searchable_text(hit, context)
      agreements = agreements_in(text)
      return Grade.new(level: 'medium', reason: NAME_ONLY) if agreements.empty?
      return medium_without_incident(agreements) unless incident_in?(text)

      Grade.new(level: 'high', reason: "name and #{agreements.join(' and ')} and incident")
    end

    private

    def medium_without_incident(agreements)
      reason = "name and #{agreements.join(' and ')}; incident not mentioned"
      Grade.new(level: 'medium', reason: reason)
    end

    def portrait?(hit)
      return false if DOCUMENT_EXTENSIONS.include?(extension(hit.image_url))

      words = PersonName.words(identity_text(hit))
      !words.intersect?(NOT_A_PORTRAIT_WORDS)
    end

    def incident_in?(text)
      PersonName.words(text).intersect?(INCIDENT_WORDS)
    end

    def extension(url)
      file_name(url).to_s.split('?').first.to_s.split('.').last.to_s.downcase
    end

    # The words that name what the photo is: title, page address, file name.
    def identity_text(hit)
      [hit.title, decoded(hit.page_url), decoded(file_name(hit.image_url))].compact.join(' ')
    end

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
