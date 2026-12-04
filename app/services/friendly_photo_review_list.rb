# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

# Runs the web photo search for cases that have no photo and returns a
# Markdown review list. Read only: the database refuses writes while it runs,
# and no photo is attached.
class FriendlyPhotoReviewList
  DEFAULT_LIMIT = 10
  MAX_LIMIT = 50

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
    without_upload.reject { |this_case| reviewed_portrait?(this_case) }.first(limit)
  end

  def self.reviewed_portrait?(this_case)
    FriendlyPhotos::SourcePolicy.allowed_image_url?(this_case.default_avatar_url.to_s)
  end
  private_class_method :reviewed_portrait?

  def initialize(limit:, finder:)
    unless limit.between?(1, MAX_LIMIT)
      raise ArgumentError, "limit must be between 1 and #{MAX_LIMIT}"
    end

    @limit = limit
    @finder = finder
  end

  def call
    ActiveRecord::Base.while_preventing_writes do
      FriendlyPhotos::ReviewList.new(search: @finder.method(:call)).call(entries)
    end
  end

  private

  def entries
    self.class.missing_photo_cases(@limit).map do |this_case|
      FriendlyPhotos::ReviewList::Entry.new(
        title: this_case.title,
        path: Rails.application.routes.url_helpers.case_friendly_photo_path(this_case),
        name: self.class.search_name(this_case),
        city: this_case.city.to_s
      )
    end
  end
end
