# frozen_string_literal: true

require 'csv'
require_relative '../../../../lib/friendly_photos/proof'

# Shared builders for the visual proof specs.
module ProofHelpers
  NEWS_HEADERS = %w[person_name status match_reason case_slugs incident_date city state image_url owner
                    flagged_booking_photo flagged_scene_or_injury].freeze
  IMAGE_HEADERS = %w[person_name status match_reason case_slugs incident_date city state image_url
                     candidate_source license].freeze

  def news_row(name, status, **fields)
    { 'person_name' => name, 'status' => status, 'match_reason' => 'image caption names the person',
      'case_slugs' => "repo_dump_2020:#{name.downcase.tr(' ', '-')}", 'incident_date' => '2017-08-29',
      'city' => 'Chicago', 'state' => 'Illinois', 'image_url' => "https://news.example.com/#{name[0]}.jpg",
      'owner' => 'Chicago News', 'flagged_booking_photo' => 'no', 'flagged_scene_or_injury' => 'no' }
      .merge(fields.transform_keys(&:to_s))
  end

  def image_row(name, **fields)
    { 'person_name' => name, 'status' => 'unsure', 'match_reason' => 'name only',
      'case_slugs' => "repo_dump_2020:#{name.downcase.tr(' ', '-')}", 'incident_date' => '2012-10-01',
      'city' => 'Portland', 'state' => 'Oregon', 'image_url' => 'https://live.staticflickr.com/1/a.jpg',
      'candidate_source' => 'openverse', 'license' => 'by-nc-nd' }.merge(fields.transform_keys(&:to_s))
  end

  def write_csv(path, headers, rows)
    CSV.open(path, 'w', write_headers: true, headers: headers) do |csv|
      rows.each { |row| csv << headers.map { |header| row[header] } }
    end
  end

  # Returns a fixed image for any address, or raises the error code given
  # for that address.
  class FakeImageFetcher
    attr_reader :asked, :bodies, :cut

    def initialize(errors = {})
      @errors = errors
      @asked = []
      @bodies = {}
      @cut = []
    end

    def get(url)
      @asked << url
      raise FriendlyPhotos::RequestError, @errors[url] if @errors.key?(url)

      FriendlyPhotos::ImageFetcher::Image.new(url: url, body: @bodies.fetch(url, "\x89PNG".b), extension: 'png',
                                              cut_short: @cut.include?(url))
    end
  end

  # Records each screenshot request and writes a placeholder PNG.
  class FakeScreenshotter
    attr_reader :calls

    def initialize
      @calls = []
    end

    def call(html_path:, png_path:, width:, height:)
      @calls << { html_path: html_path, png_path: png_path, width: width, height: height }
      File.binwrite(png_path, "\x89PNG".b)
    end
  end
end
