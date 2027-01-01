# frozen_string_literal: true

# Helper for case pages.
module CasesHelper
  def case_died_subtitle(this_case)
    line = 'Died'
    line = "#{line} #{visitor_dates.long(this_case.date)}" if this_case.date.present?
    if this_case.city.present? && this_case.state
      line = "#{line}, in #{this_case.city}, #{this_case.state.name}"
    end
    line
  end

  def case_no_photo_label(subject_name)
    name = subject_name.presence || 'This person'
    "#{name}, no photograph on file"
  end

  def case_subject_initials(subject_name)
    subject_name.to_s.split.first(2).filter_map { |word| word[0] }.join.upcase
  end

  # Shown only when a resource link changed or failed a check. Healthy links carry no badge.
  def case_resource_link_badge(link)
    CaseResourceLinks.badge_for(link)
  end

  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  def case_portrait_url(this_case)
    reviewed = reviewed_portrait_url(this_case)
    return reviewed if reviewed
    return this_case.avatar.large_avatar.url if this_case.avatar?

    nil
  end

  # The small photo for a case row. A hidden or removed photo stays off lists.
  # The row links to the case page, which carries the photo's credit.
  def case_list_photo_url(this_case)
    return if this_case.photo_hidden? || this_case.photo_removed?

    reviewed_portrait_url(this_case) || (this_case.avatar.medium_avatar.url if this_case.avatar?)
  end

  # The credit to show under the portrait, or nil when the page shows an
  # upload or has nothing to credit.
  def case_portrait_attribution(this_case)
    return unless reviewed_portrait_url(this_case)

    attribution = this_case.portrait_attribution
    attribution unless attribution.empty?
  end

  private

  def reviewed_portrait_url(this_case)
    FriendlyPhotos::SourcePolicy.reviewed_portrait_url(this_case.default_avatar_url)
  end
end
