# frozen_string_literal: true

require 'digest'
require 'json'

# Credit for a reviewed portrait reused from an openly licensed source,
# stored in the portrait_* columns and shown under the photo.
module PortraitCredit
  extend ActiveSupport::Concern

  REVIEWED_PORTRAIT_HISTORY_PREFIX = 'Applied reviewed profile picture '

  included do
    before_save :drop_reviewed_portrait, if: :clear_reviewed_portrait
    after_save { self.clear_reviewed_portrait = false }
  end

  # Set from the case edit form to drop a reviewed portrait. The case page
  # then falls back to the uploaded image, or the default icon. A plain
  # accessor rather than a model attribute, so it never reaches case history.
  attr_reader :clear_reviewed_portrait

  # Token identifying the reviewed portrait selection the edit form showed.
  # Clearing goes ahead only while it still matches what is stored, so a stale
  # form can't erase a portrait someone chose after the form was opened.
  attr_accessor :reviewed_portrait_seen

  STALE_PORTRAIT_ERROR = 'The reviewed photo changed after this form was opened. ' \
                         'Reload the page and try again.'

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

  # Stable token identifying the current reviewed portrait selection (its URL,
  # credit fields, and latest reviewed-portrait history row). Comparing this
  # token instead of the URL alone prevents a stale form from erasing a newer
  # selection even when the editor re-selected the same URL or updated credit.
  def reviewed_portrait_token
    return nil if new_record?

    url = FriendlyPhotos::SourcePolicy.reviewed_portrait_url(default_avatar_url)
    return nil if url.blank?

    Digest::SHA256.hexdigest(JSON.generate(reviewed_portrait_identity_parts(url)))
  end

  private

  def reviewed_portrait_identity_parts(url)
    [
      url,
      portrait_creator.to_s,
      portrait_source_url.to_s,
      portrait_license.to_s,
      portrait_license_url.to_s,
      latest_reviewed_portrait_version_id
    ]
  end

  def removing_avatar_under_reviewed_portrait?
    ActiveModel::Type::Boolean.new.cast(remove_avatar) &&
      !clear_reviewed_portrait &&
      FriendlyPhotos::SourcePolicy.reviewed_portrait_url(default_avatar_url).present?
  end

  def drop_reviewed_portrait
    unless stored_portrait_matches_seen?
      self.clear_reviewed_portrait = false
      errors.add(:base, STALE_PORTRAIT_ERROR)
      throw :abort
    end

    self.default_avatar_url = avatar.url
    self.portrait_attribution = FriendlyPhotos::Attribution.new
  end

  # Reads the stored selection identity with a row lock inside the save's
  # transaction, the same lock FriendlyPhotoAttacher takes, so a choice can't
  # land in between.
  def stored_portrait_matches_seen?
    return false if new_record?

    seen = reviewed_portrait_seen.to_s.strip
    return false if seen.empty?

    locked = self.class.lock.find_by(id:)
    stored = locked&.reviewed_portrait_token
    stored.present? && stored == seen
  end

  def latest_reviewed_portrait_version_id
    versions.where('comment LIKE ?', "#{REVIEWED_PORTRAIT_HISTORY_PREFIX}%").maximum(:id).to_i
  end
end
