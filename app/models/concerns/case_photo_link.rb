# frozen_string_literal: true

module CasePhotoLink
  extend ActiveSupport::Concern

  included do
    enum :photo_status, {
      shown: 'shown',
      hidden: 'hidden',
      removed: 'removed'
    }, prefix: :photo, validate: { allow_nil: true }
  end

  # A reviewer hid or removed the photo, so pages must not show one.
  def photo_withheld?
    photo_hidden? || photo_removed?
  end
end
