# frozen_string_literal: true

# Helper for case pages.
module CasesHelper
  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  def case_portrait_url(this_case)
    reviewed = reviewed_portrait_url(this_case)
    return reviewed if reviewed
    return this_case.avatar.large_avatar.url if this_case.avatar?

    nil
  end

  private

  def reviewed_portrait_url(this_case)
    url = this_case.default_avatar_url.to_s
    return unless FriendlyPhotos::SourcePolicy.allowed_image_url?(url)

    url
  end
end
