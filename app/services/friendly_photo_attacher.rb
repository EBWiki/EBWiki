# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

class FriendlyPhotoAttacher
  class Rejected < ArgumentError; end

  def initialize(record:, hit:)
    @record = record
    @hit = hit
  end

  def call
    # Lock the case row before checking photo_status and writing so an
    # overlapping hide/remove or edit can't race with the attach or history
    # reads, even when the portrait URL is already saved and update! changes
    # nothing.
    @record.with_lock do
      outcome = FriendlyPhotos::ApplyCandidate.new.call(hit: @hit, record: @record)
      raise Rejected, outcome.error unless outcome.success

      save_choice
    end
  end

  private

  def save_choice
    previous_id = newest_version_id
    @record.portrait_attribution = FriendlyPhotos::Attribution.from_hit(@hit)
    # The row is written with its photo comment and the photo-choice event, so
    # CaseVersion files it as a photo choice and leaves ordinary edits alone.
    @record.history_comment = history_comment
    @record.paper_trail_event = CaseVersion::PHOTO_CHOICE_EVENT
    @record.update!(default_avatar_url: @hit.image_url)
    record_history_row(previous_id)
  ensure
    @record.history_comment = nil
    @record.paper_trail_event = nil
  end

  def newest_version_id
    version_rows.pick(:id)
  end

  def record_history_row(previous_id)
    note_unchanged_portrait if version_rows.pick(:id) == previous_id
  end

  # Choosing a portrait that is already saved changes no case field, so
  # PaperTrail would copy the last edit's time onto the forced version. Each
  # choice gets its own row, dated when the editor made it.
  def note_unchanged_portrait
    @record.paper_trail.save_with_version
    fresh = version_rows.first
    return if fresh.nil?

    fresh.update!(created_at: Time.current)
  end

  def version_rows
    @record.versions.reorder(id: :desc)
  end

  def history_comment
    FriendlyPhotos::RightsPath.attach_comment(@hit)
  end
end
