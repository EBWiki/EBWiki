# frozen_string_literal: true

require 'csv'
require_relative 'attribution'
require_relative 'image_rights'

module FriendlyPhotos
  # Writes ImageReport rows as CSV, one person per line.
  class ImageReportCsv
    HEADERS = %w[
      person_name status match_confidence match_reason databases case_slugs case_urls incident_date
      city state existing_image image_url source_page_url license license_url author rights_status
      candidate_source flagged_booking_photo alternate_image_urls search_failures use_conditions
    ].freeze

    # base_urls: { 'staging' => 'https://staging.ebwiki.org', ... }
    def initialize(base_urls: {})
      @base_urls = base_urls
    end

    def generate(rows)
      CSV.generate do |csv|
        csv << HEADERS
        rows.each { |row| csv << line(row) }
      end
    end

    private

    def line(row)
      (person_cells(row.person, row) + photo_cells(row)).map { |value| safe(value) }
    end

    # person_name .. existing_image
    def person_cells(person, row)
      [
        person.name.display, row.status, row.grade&.level, row.grade&.reason,
        person.sources.join('; '), slugs(person), case_urls(person), person.date&.iso8601,
        person.city, person.state_name, person.photo_reference
      ]
    end

    # image_url .. use_conditions
    def photo_cells(row)
      hit = row.hit
      attribution = hit && Attribution.from_hit(hit)
      [
        hit&.image_url, attribution&.source_url, attribution&.license, attribution&.license_url,
        attribution&.creator, row.rights, hit&.source, booking_flag(hit),
        Array(row.alternates).map(&:image_url).join(' '), row.failures,
        hit && ImageRights.conditions(hit)
      ]
    end

    def booking_flag(hit)
      return nil unless hit

      hit.likely_mugshot ? 'yes' : 'no'
    end

    def slugs(person)
      person.cases.map { |record| "#{record.source}:#{record.slug}" }.uniq.join('; ')
    end

    def case_urls(person)
      person.cases.filter_map do |record|
        base = @base_urls[record.source]
        "#{base.chomp('/')}/cases/#{record.slug}" if base && !record.slug.empty?
      end.uniq.join(' ')
    end

    # Keeps spreadsheet apps from running a cell as a formula.
    def safe(value)
      text = value.to_s
      text.match?(/\A[=+\-@\t\r]/) ? "'#{text}" : text
    end
  end
end
