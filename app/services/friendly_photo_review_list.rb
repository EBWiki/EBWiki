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

  def self.missing_photo_cases
    ids = Case.where(avatar: [nil, '']).order(:id).filter_map do |this_case|
      next if FriendlyPhotos::SourcePolicy.allowed_image_url?(this_case.default_avatar_url.to_s)

      this_case.id
    end
    Case.where(id: ids).order(:id)
  end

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
    self.class.missing_photo_cases.limit(@limit).map do |this_case|
      FriendlyPhotos::ReviewList::Entry.new(
        title: this_case.title,
        path: Rails.application.routes.url_helpers.case_friendly_photo_path(this_case),
        name: self.class.search_name(this_case),
        city: this_case.city.to_s
      )
    end
  end
end
