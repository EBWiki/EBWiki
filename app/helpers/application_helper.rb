# frozen_string_literal: true

# Main helper for the site. Helpers meant to be applicable to all pages
module ApplicationHelper
  def active_page(active_page)
    @active == active_page ? 'active' : ''
  end

  def avatar_url(user, size)
    gravatar_id = Digest::SHA256.hexdigest(user.email.strip.downcase)
    "https://gravatar.com/avatar/#{gravatar_id}?s=#{size}"
  end

  # A name's initials with the photo laid over them as a background, so a photo
  # that is missing or fails to load leaves the initials, not a broken image.
  # The name is always written beside the tile, so the tile is decoration.
  def initials_tile(name, photo_url, css_class:)
    initials = name.to_s.split.first(2).pluck(0).join.upcase
    content_tag(:span, class: ['ebwiki-initials-tile', css_class], 'aria-hidden': 'true') do
      safe_join([initials, (photo_layer(photo_url) if photo_url.present?)])
    end
  end

  def active_page_link(page, remote)
    content_tag :a, page, remote: remote, rel: link_text(page)
  end

  def page_link(page, url, remote)
    link_to page, url, remote: remote, rel: link_text(page)
  end

  def link_text(page)
    return 'next' if page.next?
    return 'prev' if page.prev?

    nil
  end

  def display_updated_at(object)
    object.updated_at.to_fs(:stamp)
  end

  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  private

  # Quotes, backslashes and line breaks are percent encoded so the address
  # cannot end the CSS string early.
  def photo_layer(url)
    safe_url = url.to_s.gsub(/["\\\n\r]/) { |char| format('%%%02X', char.ord) }
    content_tag(:span, '', class: 'ebwiki-initials-tile__photo',
                           style: "background-image: url(\"#{safe_url}\")")
  end
end
