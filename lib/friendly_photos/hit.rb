# frozen_string_literal: true

module FriendlyPhotos
  Hit = Struct.new(
    :source,
    :title,
    :image_url,
    :preview_url,
    :page_url,
    :license,
    :license_url,
    :author,
    :description,
    :likely_mugshot,
    # Longer words from the source page, read only to match the case.
    :page_text,
    # True when the result's words match the case's name, place and year.
    :case_match,
    keyword_init: true
  )
end
