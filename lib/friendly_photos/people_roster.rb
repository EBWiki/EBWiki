# frozen_string_literal: true

require_relative 'person'

module FriendlyPhotos
  # Merges case records from one or more EBWiki databases into one list of
  # people. See Person for when two names count as the same person.
  class PeopleRoster
    include Enumerable

    def initialize(records)
      @people = {}
      records.each { |record| add(record) }
    end

    def each(&)
      sorted.each(&)
    end

    def size
      @people.size
    end

    private

    def add(record)
      record.person_names.each do |name|
        next if PersonName.new(name).empty?

        key = Person.key_for(name, record)
        (@people[key] ||= Person.new(name: name)).add(record)
      end
    end

    def sorted
      @people.values.sort_by { |person| [person.name.key, person.date&.iso8601.to_s] }
    end
  end
end
