# frozen_string_literal: true

module Maps
  # One case drawn as a pin on the case map.
  #
  # A pin holds only what the map shows: where the case happened, its title, its city and the
  # path to its page. It is built from a Case record with {.for_case} and turned into the JSON
  # the browser reads with {#to_h}.
  #
  # @example
  #   pin = Maps::CasePin.for_case(this_case, url_helpers: Rails.application.routes.url_helpers)
  #   pin&.to_h # => { lat: 42.65, lng: -73.75, title: "...", city: "Albany", url: "/cases/..." }
  CasePin = Data.define(:latitude, :longitude, :title, :city, :url) do
    # Builds a pin for a case.
    #
    # @param record [#latitude, #longitude, #title, #city] a case with coordinates
    # @param url_helpers [#case_path] route helpers used to build the case's path
    # @return [Maps::CasePin, nil] nil when the case has no usable coordinates
    def self.for_case(record, url_helpers:)
      return unless Maps::CasePin.mappable?(record.latitude, record.longitude)

      new(
        latitude: Float(record.latitude),
        longitude: Float(record.longitude),
        title: record.title.to_s,
        city: record.city.to_s,
        url: url_helpers.case_path(record)
      )
    end

    # @param latitude [Numeric, String, nil]
    # @param longitude [Numeric, String, nil]
    # @return [Boolean] true when both values are numbers inside the valid range
    def self.mappable?(latitude, longitude)
      lat = Float(latitude, exception: false)
      lng = Float(longitude, exception: false)
      return false if lat.nil? || lng.nil?

      lat.between?(-90, 90) && lng.between?(-180, 180)
    end

    def initialize(latitude:, longitude:, title:, city:, url:)
      unless Maps::CasePin.mappable?(latitude, longitude)
        raise ArgumentError, "coordinates out of range: #{latitude.inspect}, #{longitude.inspect}"
      end

      super
    end

    # @return [Hash{Symbol => Object}] the shape the browser code reads
    def to_h
      { lat: latitude, lng: longitude, title:, city:, url: }
    end
  end
end
