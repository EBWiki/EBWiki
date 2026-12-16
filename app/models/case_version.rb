# frozen_string_literal: true

# History rows for cases. PaperTrail's version_limit applies to ordinary edits
# and, separately, to reviewed-photo choices, so choosing photos never pushes
# an editor's change out of a case's history. The row that records the case
# being created is never removed.
#
# A photo choice is a row whose event is PHOTO_CHOICE_EVENT. FriendlyPhotoAttacher
# sets it through PaperTrail's paper_trail_event, so an editor's summary can
# never make a row count as a photo choice. Rows written before this event
# existed are all "update" rows, so they count as ordinary edits, the same as
# before photo choices had a group of their own.
class CaseVersion < PaperTrail::Version
  PHOTO_CHOICE_EVENT = 'photo_choice'

  def self.photo_choices
    where(event: PHOTO_CHOICE_EVENT)
  end

  def self.ordinary_edits
    where.not(event: PHOTO_CHOICE_EVENT)
  end

  def photo_choice?
    event == PHOTO_CHOICE_EVENT
  end

  private

  # Replaces PaperTrail's after_create hook, which trims every non-create row
  # together. Only the group this row belongs to is trimmed, oldest first.
  def enforce_version_limit!
    limit = version_limit
    return unless limit.is_a?(Numeric)

    rows = sibling_versions.not_creates
    group = photo_choice? ? rows.photo_choices : rows.ordinary_edits
    excess = group.reorder(id: :desc).offset(limit)
    excess.each(&:destroy)
  end
end
