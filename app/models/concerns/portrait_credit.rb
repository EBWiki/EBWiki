# frozen_string_literal: true

# Credit for a reviewed portrait reused from an openly licensed source,
# stored in the portrait_* columns and shown under the photo.
module PortraitCredit
  extend ActiveSupport::Concern

  included do
    before_save :drop_reviewed_portrait, if: :clear_reviewed_portrait
    after_save { self.clear_reviewed_portrait = false }
  end

  # Set from the case edit form to drop a reviewed portrait. The case page
  # then falls back to the uploaded image, or the default icon. A plain
  # accessor rather than a model attribute, so it never reaches case history.
  attr_reader :clear_reviewed_portrait

  def clear_reviewed_portrait=(value)
    @clear_reviewed_portrait = ActiveModel::Type::Boolean.new.cast(value) || false
  end

  def portrait_attribution
    FriendlyPhotos::Attribution.new(
      creator: portrait_creator,
      source_url: portrait_source_url,
      license: portrait_license,
      license_url: portrait_license_url
    )
  end

  def portrait_attribution=(attribution)
    attribution.to_h.each { |field, value| self["portrait_#{field}"] = value }
  end

  private

  def drop_reviewed_portrait
    self.default_avatar_url = avatar.url
    self.portrait_attribution = FriendlyPhotos::Attribution.new
  end
end
