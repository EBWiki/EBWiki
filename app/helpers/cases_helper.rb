# frozen_string_literal: true

# Helper for case pages.
module CasesHelper
  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  def case_portrait_url(this_case)
    reviewed = case_reviewed_portrait_url(this_case)
    return reviewed if reviewed
    return this_case.avatar.large_avatar.url if this_case.avatar?

    nil
  end

  # The credit to show under the portrait, or nil when the page shows an
  # upload or has nothing to credit.
  def case_portrait_attribution(this_case)
    return unless case_reviewed_portrait_url(this_case)

    attribution = this_case.portrait_attribution
    attribution unless attribution.empty?
  end

  # The reviewed portrait chosen through the photo finder, or nil when the case
  # has none or the stored address isn't an allowed image host.
  def case_reviewed_portrait_url(this_case)
    FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
  end

  def reviewed_portrait_seen_value(this_case)
    if this_case.clear_reviewed_portrait
      this_case.reviewed_portrait_seen.to_s
    else
      this_case.reviewed_portrait_token
    end
  end

  def avatar_seen_value(this_case)
    if ActiveModel::Type::Boolean.new.cast(this_case.remove_avatar)
      this_case.avatar_seen.to_s
    else
      this_case.avatar_token
    end
  end
end
