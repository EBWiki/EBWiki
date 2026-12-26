# frozen_string_literal: true

require 'digest'
require 'json'

# Credit for a reviewed portrait reused from an openly licensed source,
# stored in the portrait_* columns and shown under the photo.
module PortraitCredit
  extend ActiveSupport::Concern

  REVIEWED_PORTRAIT_HISTORY_PREFIX = 'Applied reviewed profile picture '

  included do
    before_save :guard_stale_portrait_removals
    before_save :drop_reviewed_portrait, if: :clear_reviewed_portrait
    after_save { self.clear_reviewed_portrait = false }
  end

  # Set from the case edit form to drop a reviewed portrait. The case page
  # then falls back to the uploaded image, or the default icon. A plain
  # accessor rather than a model attribute, so it never reaches case history.
  attr_reader :clear_reviewed_portrait

  # Tokens identifying the reviewed portrait and uploaded image the edit form
  # showed. Removal goes ahead only while the stored values still match, so a
  # stale form can't erase a replacement chosen after the form was opened.
  attr_accessor :reviewed_portrait_seen, :avatar_seen

  STALE_PORTRAIT_ERROR = 'The reviewed photo changed after this form was opened. ' \
                         'Reload the page and try again.'
  STALE_AVATAR_ERROR = 'The uploaded image changed after this form was opened. ' \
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

  def reviewed_portrait_token
    return nil if new_record?

    url = FriendlyPhotos::SourcePolicy.reviewed_portrait_url(default_avatar_url)
    return nil if url.blank?

    Digest::SHA256.hexdigest(JSON.generate(reviewed_portrait_identity_parts(url)))
  end

  def avatar_token
    return nil if new_record?

    identifier = self[:avatar].to_s
    return nil if identifier.blank?

    Digest::SHA256.hexdigest(JSON.generate([identifier, latest_avatar_version_id]))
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

  def removing_uploaded_avatar?
    ActiveModel::Type::Boolean.new.cast(remove_avatar) && !avatar.cached?
  end

  def removing_avatar_under_reviewed_portrait?
    removing_uploaded_avatar? &&
      !clear_reviewed_portrait &&
      FriendlyPhotos::SourcePolicy.reviewed_portrait_url(default_avatar_url).present?
  end

  def guard_stale_portrait_removals
    stale_portrait = stale_removal_rejected?(
      :clear_reviewed_portrait, reviewed_portrait_seen,
      :reviewed_portrait_token, STALE_PORTRAIT_ERROR
    )
    stale_avatar = removing_uploaded_avatar? && stale_removal_rejected?(
      :remove_avatar, avatar_seen, :avatar_token, STALE_AVATAR_ERROR
    )
    throw :abort if stale_portrait || stale_avatar
  end

  def stale_removal_rejected?(flag_attr, seen_value, token_method, error_message)
    return false unless ActiveModel::Type::Boolean.new.cast(public_send(flag_attr))
    return false if stored_token_matches_seen?(seen_value, token_method)

    public_send(:"#{flag_attr}=", false)
    errors.add(:base, error_message)
    true
  end

  def drop_reviewed_portrait
    self.default_avatar_url = avatar.url
    self.portrait_attribution = FriendlyPhotos::Attribution.new
  end

  # Reads the stored identity with a row lock inside the save's transaction,
  # the same lock FriendlyPhotoAttacher takes, so a change can't land in between.
  def stored_token_matches_seen?(seen_value, token_method)
    return false if new_record?

    seen = seen_value.to_s.strip
    return false if seen.empty?

    stored = self.class.lock.find_by(id:)&.public_send(token_method)
    stored.present? && stored == seen
  end

  def latest_reviewed_portrait_version_id
    versions.where('comment LIKE ?', "#{REVIEWED_PORTRAIT_HISTORY_PREFIX}%").maximum(:id).to_i
  end

  def latest_avatar_version_id
    versions.where(
      'object_changes LIKE ? OR object_changes LIKE ?',
      "avatar:\n%",
      "%\navatar:\n%"
    ).maximum(:id).to_i
  end
end
