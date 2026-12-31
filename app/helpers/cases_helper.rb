# frozen_string_literal: true

# Helper for case pages.
module CasesHelper
  WITHHELD_PHOTO_HISTORY_COMMENT =
    "Reviewed photo applied. Details not shown: this case's photo is hidden or removed."

  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  # The portrait to show on case pages and case cards, or nil for the
  # placeholder: no photo, or one a reviewer hid or removed.
  def case_portrait_url(this_case)
    return if this_case.photo_withheld?

    reviewed = reviewed_portrait_url(this_case)
    return reviewed if reviewed
    return this_case.avatar.large_avatar.url if this_case.avatar?

    nil
  end

  # The credit to show under the portrait, or nil when the page shows an
  # upload or placeholder, or has nothing to credit.
  def case_portrait_attribution(this_case)
    return if this_case.photo_withheld?
    return unless reviewed_portrait_url(this_case)

    attribution = this_case.portrait_attribution
    attribution unless attribution.empty?
  end

  # The summary to show for a history row. A photo choice names the photo, its
  # license and its rights link, so those stay off the page while the case's
  # photo is withheld. The stored row is not changed.
  def case_history_comment(this_case, version)
    return version.comment unless this_case.photo_withheld? && photo_choice_row?(version)

    WITHHELD_PHOTO_HISTORY_COMMENT
  end

  private

  def reviewed_portrait_url(this_case)
    FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
  end

  # Rows written before photo choices had their own event are "update" rows,
  # so those are recognized by the shape of the comment the app wrote.
  def photo_choice_row?(version)
    return true if version.photo_choice?

    FriendlyPhotos::RightsPath::ATTACH_COMMENT_SHAPE.match?(version.comment.to_s) &&
      changed_photo_or_nothing?(version)
  end

  # Choosing a photo changed the photo fields, or nothing when that photo was
  # already saved. A summary an editor typed in the same shape came with a
  # change elsewhere on the case. Unreadable changes read as none.
  def changed_photo_or_nothing?(version)
    fields = version.changeset.to_h.keys
    fields.empty? || fields.any? { |field| field.match?(/\A(default_avatar_url\z|portrait_)/) }
  end
end
