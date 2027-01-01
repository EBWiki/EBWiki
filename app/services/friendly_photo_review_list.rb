# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')
require Rails.root.join('lib/staging_railway_hosts')

# Runs the web photo search for cases that have no photo and returns a
# Markdown review list. Active Record prevents writes while it runs.
class FriendlyPhotoReviewList
  DEFAULT_LIMIT = 10
  MAX_LIMIT = 50
  # Raised for a case count outside 1 to MAX_LIMIT; its message is meant for
  # the person who typed the count.
  class InvalidLimit < ArgumentError; end
  HOST_LABEL = /[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?/i
  HOSTNAME = /\A#{HOST_LABEL}(?:\.#{HOST_LABEL})*\z/
  private_constant :HOST_LABEL
  private_constant :HOSTNAME

  def self.call(limit: DEFAULT_LIMIT, finder: FriendlyPhotoFinder)
    new(limit: limit, finder: finder).call
  end

  def self.search_name(this_case)
    this_case.subjects.order(:id).pick(:name).presence || this_case.title.to_s
  end

  # Visit cases in ID order. Use the case page's rule for a missing photo:
  # no uploaded photo and no reviewed portrait URL.
  # A leftover upload URL or placeholder in default_avatar_url doesn't count.
  def self.missing_photo_cases(limit)
    without_upload = Case.where(avatar: [nil, '']).includes(:state).find_each.lazy
    without_upload.reject do |this_case|
      FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
    end.first(limit)
  end

  def initialize(limit:, finder:)
    unless limit.is_a?(Integer) && limit.between?(1, MAX_LIMIT)
      raise InvalidLimit, "limit must be a whole number from 1 to #{MAX_LIMIT}"
    end

    @limit = limit
    @finder = finder
  end

  def call
    configured_hosts = %w[HOST RAILWAY_PUBLIC_DOMAIN].filter_map do |key|
      StagingRailwayHosts.normalize_host(ENV.fetch(key, nil))
    end
    host = configured_hosts.find { |value| value.length <= 253 && HOSTNAME.match?(value) }
    raise ArgumentError, 'Set HOST or RAILWAY_PUBLIC_DOMAIN to the site hostname' unless host

    ActiveRecord::Base.while_preventing_writes do
      FriendlyPhotos::ReviewList.new(search: @finder.method(:call)).call(entries(host))
    end
  end

  private

  def entries(host)
    self.class.missing_photo_cases(@limit).map { |this_case| entry(this_case, host) }
  end

  def entry(this_case, host)
    FriendlyPhotos::ReviewList::Entry.new(
      title: this_case.title,
      url: photo_page_url(this_case, host),
      name: self.class.search_name(this_case),
      city: this_case.city.to_s,
      state: this_case.state&.name,
      year: this_case.date&.year
    )
  end

  def photo_page_url(this_case, host)
    Rails.application.routes.url_helpers
         .case_friendly_photo_url(this_case, host: host, protocol: 'https')
  end
end
