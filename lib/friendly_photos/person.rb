# frozen_string_literal: true

require_relative 'person_name'

module FriendlyPhotos
  # One person across every EBWiki database they appear in. A person is the
  # same when the name matches and the incident date matches (or, with no
  # date on record, the state does). A name alone never merges two people.
  class Person
    attr_reader :name, :cases

    def self.key_for(name, record)
      [PersonName.new(name).key, record.date&.iso8601 || "state:#{record.state_name.downcase}"]
    end

    def initialize(name:, cases: [])
      @name = PersonName.new(name)
      @cases = cases
    end

    def add(record)
      @cases << record unless @cases.include?(record)
      self
    end

    def photo?
      cases.any?(&:photo?)
    end

    def photo_reference
      cases.filter_map(&:photo_reference).first
    end

    def sources
      cases.map(&:source).uniq
    end

    def date
      cases.filter_map(&:date).min
    end

    def city
      first_present(:city)
    end

    def state_name
      first_present(:state_name)
    end

    # Every source link from every case about this person, each once.
    def source_urls
      cases.flat_map(&:source_urls).uniq
    end

    def places
      cases.flat_map { |record| [record.city, record.state_name] }.reject(&:empty?).uniq
    end

    private

    def first_present(field)
      cases.map { |record| record.public_send(field) }.find { |value| !value.empty? }.to_s
    end
  end
end
