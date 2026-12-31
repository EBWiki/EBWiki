# frozen_string_literal: true

require_relative 'person_name'

module FriendlyPhotos
  # Says whether a result's own words agree with a case: they name the person,
  # give the case's city or state, and give the year of the case date. A result
  # that only names the person can be about someone else.
  class CaseMatch
    CONFIRMED = 'name, place and year match'
    NAME_ONLY = 'name only, not confirmed'

    # Longer names of other places that contain a case's city or state.
    OTHER_CITIES = { 'york' => ['new york'], 'orleans' => ['new orleans'] }.freeze
    OTHER_STATES = {
      'kansas' => ['kansas city'],
      'virginia' => ['west virginia'],
      'washington' => ['washington dc', 'washington d c']
    }.freeze

    def self.label(hit)
      hit.case_match ? CONFIRMED : NAME_ONLY
    end

    def initialize(person:, city: nil, state: nil, year: nil)
      @person = person
      @places = places(city => OTHER_CITIES, state => OTHER_STATES)
      @year = year.to_s
    end

    def match?(hit)
      return false if @year.empty? || @places.empty?

      texts = [hit.title, hit.description, hit.page_text].map { |text| readable(text) }
      names_person?(texts) && gives_year?(texts) && gives_place?(texts)
    end

    private

    # A place that shares a word with the person's name is left out, so that a
    # surname such as Jackson cannot stand in for the city of Jackson.
    def places(names)
      names.filter_map do |name, others|
        words = PersonName.all_words(name)
        next if words.empty? || words.intersect?(@person.tokens)

        place = words.join(' ')
        [place, others.fetch(place, [])]
      end
    end

    # File titles join words with underscores.
    def readable(text)
      text.to_s.tr('_', ' ')
    end

    def names_person?(texts)
      texts.any? { |text| @person.found_in?(text) }
    end

    def gives_year?(texts)
      texts.any? { |text| PersonName.all_words(text).include?(@year) }
    end

    def gives_place?(texts)
      texts.any? do |text|
        words = " #{PersonName.all_words(text).join(' ')} "
        @places.any? { |place, others| without(words, others).include?(" #{place} ") }
      end
    end

    # The spaces around a name are looked at but not taken, so that the same
    # name twice in a row is left out both times.
    def without(words, others)
      others.reduce(words) { |rest, other| rest.gsub(/(?<= )#{Regexp.escape(other)}(?= )/, '|') }
    end
  end
end
