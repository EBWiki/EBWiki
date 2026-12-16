# frozen_string_literal: true

require Rails.root.join('lib/friendly_photos/rights_path')

# History rows for cases. PaperTrail's version_limit applies to ordinary edits
# and, separately, to reviewed-photo choices, so choosing photos never pushes
# an editor's change out of a case's history. The row that records the case
# being created is never removed.
class CaseVersion < PaperTrail::Version
  PHOTO_CHOICE_PREFIX = FriendlyPhotos::RightsPath::ATTACH_COMMENT_PREFIX

  def self.photo_choices
    where('comment LIKE ?', "#{sanitize_sql_like(PHOTO_CHOICE_PREFIX)}%")
  end

  def self.ordinary_edits
    where.not(id: photo_choices.select(:id))
  end

  def photo_choice?
    comment.to_s.start_with?(PHOTO_CHOICE_PREFIX)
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
