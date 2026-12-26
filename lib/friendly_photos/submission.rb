# frozen_string_literal: true

require_relative 'hit'

module FriendlyPhotos
  class Submission
    FIELDS = %i[
      source title image_url page_url license license_url author description
    ].freeze

    def self.hit(values)
      attrs = {}
      FIELDS.each { |field| attrs[field] = values[field].to_s.strip }
      attrs[:likely_mugshot] = values[:likely_mugshot].to_s == '1'
      Hit.new(**attrs)
    end
  end
end
