# frozen_string_literal: true

module Maps
  # Builds the public JSON payload for map and globe views.
  class PublicCasePoints
    PUBLIC_FIELDS = %i[id name date city state lat lng url].freeze

    def self.call(cases: Case.with_location.includes(:state), exact_coordinates: false)
      new(cases: cases, exact_coordinates:).as_json
    end

    def initialize(cases:, url_helpers: Rails.application.routes.url_helpers,
                   exact_coordinates: false)
      @cases = cases
      @url_helpers = url_helpers
      @exact_coordinates = exact_coordinates
    end

    def as_json
      @cases.filter_map { |record| point_for(record) }
    end

    private

    def point_for(record)
      return unless mappable?(record)

      public_point(record)
    end

    def mappable?(record)
      Maps::CasePin.mappable?(record.latitude, record.longitude)
    end

    def public_point(record)
      lat, lng = coordinates_for(record)
      {
        id: record.id, name: record.title, date: record.date&.iso8601,
        city: record.city, state: state_label(record), lat:, lng:,
        url: @url_helpers.case_path(record)
      }
    end

    def coordinates_for(record)
      if @exact_coordinates
        [record.latitude.to_f, record.longitude.to_f]
      else
        PublicCoordinate.coarsen(record.latitude, record.longitude)
      end
    end

    def state_label(record)
      record.state&.ansi_code.presence || record.state&.name
    end
  end
end
