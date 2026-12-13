# frozen_string_literal: true

require_relative '../page_fetcher'

module FriendlyPhotos
  module Proof
    # Fetches an image with the same limits as PageFetcher (redirects, size
    # cap, no private addresses), keeping the bytes as they are. Errors come
    # back as RequestError: http_403, network_error, not_image and so on.
    class ImageFetcher < PageFetcher
      IMAGE_TYPES = %r{\A\s*image/(jpeg|jpg|png|webp|gif)}i
      EXTENSIONS = { 'jpeg' => 'jpg', 'jpg' => 'jpg', 'png' => 'png', 'webp' => 'webp',
                     'gif' => 'gif' }.freeze

      Image = Struct.new(:url, :body, :extension, keyword_init: true)

      private

      def page_from(url, response)
        raise RequestError, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

        type = response['Content-Type'].to_s[IMAGE_TYPES, 1]
        raise RequestError, 'not_image' unless type

        Image.new(url: url, body: response.body.to_s.b, extension: EXTENSIONS.fetch(type.downcase))
      end

      def build_request(uri)
        request = super
        request['Accept'] = 'image/jpeg,image/png,image/webp,image/gif'
        request
      end
    end
  end
end
