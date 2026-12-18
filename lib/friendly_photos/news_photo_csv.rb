# frozen_string_literal: true

require 'csv'
require_relative 'site_avatar'

module FriendlyPhotos
  # Writes NewsPhotoReport rows as CSV, one person per line, with each
  # photo's owner and what it takes to use it.
  class NewsPhotoCsv
    HEADERS = %w[
      person_name status match_confidence match_reason databases case_slugs case_urls incident_date
      city state image_url image_size fits_case_photo article_url archive_url owner page_title
      author published
      flagged_booking_photo flagged_scene_or_injury rights alternate_image_urls links_tried
      links_read
    ].freeze

    WIKIPEDIA = /(\A|\.)wikipedia\.org\z/i

    # base_urls: { 'staging' => 'https://staging.ebwiki.org', ... }
    def initialize(base_urls: {})
      @base_urls = base_urls
    end

    def generate(rows)
      CSV.generate do |csv|
        csv << HEADERS
        rows.each { |row| csv << line(row).map { |value| safe(value) } }
      end
    end

    private

    def line(row)
      [row.person.name.display, row.status, *grade_cells(row.finding&.grade),
       *person_cells(row.person), *photo_cells(row.finding), *tail_cells(row)]
    end

    def grade_cells(grade)
      [grade&.level, grade&.reason]
    end

    def tail_cells(row)
      [Array(row.alternates).map(&:image_url).join(' '), row.tried, row.reached]
    end

    # databases .. state
    def person_cells(person)
      [person.sources.join('; '), slugs(person), case_urls(person), person.date&.iso8601,
       person.city, person.state_name]
    end

    # image_url .. rights
    def photo_cells(finding)
      return Array.new(12) if finding.nil?

      page = finding.page
      [page.image_url, *size_cells(finding.image_size), finding.article_url, finding.archive_url,
       page.owner, page.title, page.author, page.published, *flags(finding.grade), rights(page)]
    end

    # The photo's width x height, and whether it fills the 250x250 case
    # picture: yes, no (too small) or unknown when its size couldn't be read.
    def size_cells(size)
      return [nil, 'unknown'] if size.nil?

      [size.to_s, SiteAvatar.fits?(size) ? 'yes' : 'no']
    end

    def flags(grade)
      [grade.booking, grade.scene].map { |flag| flag ? 'yes' : 'no' }
    end

    def rights(page)
      if page.host.match?(WIKIPEDIA)
        'Wikipedia page image: check the license on its file page'
      else
        "copyrighted; owner: #{page.owner}; needs permission or a fair-use call"
      end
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
