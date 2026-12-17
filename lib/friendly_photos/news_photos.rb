# frozen_string_literal: true

# The news and memorial photo report. Kept apart from friendly_photos.rb
# because it needs Nokogiri, which the portrait search does not.
require_relative 'page_fetcher'
require_relative 'image_fetcher'
require_relative 'image_size_probe'
require_relative 'article_page'
require_relative 'wayback_lookup'
require_relative 'news_match'
require_relative 'news_photo_search'
require_relative 'news_photo_report'
require_relative 'news_photo_csv'

module FriendlyPhotos
  # Names this file for Rails' autoloader, which expects news_photos.rb to
  # define FriendlyPhotos::NewsPhotos. Requiring the file loads the report's
  # classes listed above.
  module NewsPhotos
  end
end
