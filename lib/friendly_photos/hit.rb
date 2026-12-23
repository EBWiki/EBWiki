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
    keyword_init: true
  )
end
