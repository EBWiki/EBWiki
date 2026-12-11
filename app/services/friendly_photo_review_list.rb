# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')
require Rails.root.join('lib/staging_railway_hosts')

# Runs the web photo search for cases that have no photo and returns a
# Markdown review list. Read only: the database refuses writes while it runs,
# and no photo is attached.
class FriendlyPhotoReviewList
  DEFAULT_LIMIT = 10
  MAX_LIMIT = 50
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

  # Oldest first, matching what a case page shows: no uploaded photo, and no
  # reviewed portrait URL that CasesHelper#case_portrait_url would display.
  # A leftover upload URL or placeholder in default_avatar_url doesn't count.
  def self.missing_photo_cases(limit)
    without_upload = Case.where(avatar: [nil, '']).find_each.lazy
    without_upload.reject do |this_case|
      FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
    end.first(limit)
  end

  def initialize(limit:, finder:)
    unless limit.between?(1, MAX_LIMIT)
      raise ArgumentError, "limit must be between 1 and #{MAX_LIMIT}"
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
    routes = Rails.application.routes.url_helpers
    self.class.missing_photo_cases(@limit).map do |this_case|
      FriendlyPhotos::ReviewList::Entry.new(
        title: this_case.title,
        url: routes.case_friendly_photo_url(this_case, host: host, protocol: 'https'),
        name: self.class.search_name(this_case),
        city: this_case.city.to_s
      )
    end
  end
end
