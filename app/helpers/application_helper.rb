# frozen_string_literal: true

# Main helper for the site. Helpers meant to be applicable to all pages
module ApplicationHelper
  def active_page(active_page)
    @active == active_page ? 'active' : ''
  end

  def avatar_url(user, size)
    gravatar_id = Digest::SHA256.hexdigest(user.email.strip.downcase)
    "https://gravatar.com/avatar/#{gravatar_id}?s=#{size}&d=blank"
  end

  # A name's initials with the photo laid over them. The photo has empty alt
  # text, so one that is missing or fails to load leaves the initials showing
  # and no broken image. Without a name the tile carries no initials.
  def initials_tile(name, photo_url, css_class:)
    content_tag(:span, **initials_tile_attributes(name, photo_url, css_class)) do
      safe_join([initials_for_tile(name), (photo_layer(photo_url) if photo_url.present?)])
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

  # Dates in the order this visitor's browser language uses.
  def visitor_dates
    @visitor_dates ||= VisitorDates.from_header(request.headers['Accept-Language'])
  end

  def display_updated_at(object)
    visitor_dates.stamp(object.updated_at)
  end

  def link_to_case_title(this_case, length)
    link_to truncate(this_case.title, length: length), this_case
  end

  private

  def initials_for_tile(name)
    name.to_s.split.first(2).pluck(0).join.upcase
  end

  def initials_tile_attributes(name, photo_url, css_class)
    attrs = { class: ['ebwiki-initials-tile', css_class] }
    if name.present? && photo_url.blank?
      attrs[:role] = 'img'
      attrs['aria-label'] = "#{name}, no photograph on file"
    else
      attrs['aria-hidden'] = 'true'
    end
    attrs
  end

  def photo_layer(url)
    tag.img(src: url.to_s, alt: '', class: 'ebwiki-initials-tile__photo')
  end
end
