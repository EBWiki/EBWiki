# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos')

class FriendlyPhotoAttacher
  def initialize(record:, hit:)
    @record = record
    @hit = hit
  end

  def call
    outcome = FriendlyPhotos::ApplyCandidate.new.call(hit: @hit)
    raise ArgumentError, outcome.error unless outcome.success

    # Lock the case row so an overlapping edit can't commit its version between
    # the two history reads, even when the portrait URL is already saved and
    # update! changes nothing.
    @record.with_lock do
      previous_id = newest_version_id
      @record.portrait_attribution = FriendlyPhotos::Attribution.from_hit(@hit)
      @record.update!(default_avatar_url: @hit.image_url)
      rewrite_new_version(previous_id)
    end
  end

  private

  def newest_version_id
    version_rows.pick(:id)
  end

  def rewrite_new_version(previous_id)
    version = version_rows.first
    return note_unchanged_portrait if version.nil? || version.id == previous_id

    version.update!(comment: history_comment)
  end

  def note_unchanged_portrait
    return if version_rows.pick(:comment) == history_comment

    @record.paper_trail.save_with_version
    fresh = version_rows.first
    return if fresh.nil?

    fresh.update!(comment: history_comment)
  end

  def version_rows
    PaperTrail::Version.where(item_type: @record.class.base_class.name, item_id: @record.id)
                       .order(id: :desc)
  end

  def history_comment
    FriendlyPhotos::RightsPath.attach_comment(title: @hit.title, hit: @hit)
  end
end
