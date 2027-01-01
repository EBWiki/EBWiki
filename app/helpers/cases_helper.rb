# frozen_string_literal: true

# Helper for case pages.
module CasesHelper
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

  private

  def reviewed_portrait_url(this_case)
    FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
  end
end
