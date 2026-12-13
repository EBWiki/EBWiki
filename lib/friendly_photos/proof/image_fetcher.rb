# frozen_string_literal: true

require_relative '../page_fetcher'

module FriendlyPhotos
  module Proof
    # Fetches an image with the same limits as PageFetcher (redirects, size
    # cap, no private addresses), keeping the bytes as they are. Errors come
    # back as RequestError: http_403, network_error, not_image:text/html and
    # so on.
    class ImageFetcher < PageFetcher
      IMAGE_TYPES = %r{\A\s*image/(jpeg|jpg|png|webp|gif)}i
      EXTENSIONS = { 'jpeg' => 'jpg', 'jpg' => 'jpg', 'png' => 'png', 'webp' => 'webp',
                     'gif' => 'gif' }.freeze

      Image = Struct.new(:url, :body, :extension, keyword_init: true)

      private

      def page_from(url, response)
        raise RequestError, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

        type = response['Content-Type'].to_s[IMAGE_TYPES, 1]
        raise RequestError, not_image(response['Content-Type']) unless type

        Image.new(url: url, body: response.body.to_s.b, extension: EXTENSIONS.fetch(type.downcase))
      end

      # not_image plus what the server sent instead, e.g. not_image:text/html.
      def not_image(content_type)
        sent = content_type.to_s.split(';').first.to_s.strip.downcase
        sent.empty? ? 'not_image' : "not_image:#{sent}"
      end

      def build_request(uri)
        request = super
        request['Accept'] = 'image/jpeg,image/png,image/webp,image/gif'
        request
      end
    end
  end
end
