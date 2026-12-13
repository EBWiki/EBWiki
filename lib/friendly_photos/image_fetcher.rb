# frozen_string_literal: true

require_relative 'page_fetcher'

module FriendlyPhotos
  # Fetches an image with the same limits as PageFetcher (redirects, no
  # private addresses) but a larger size cap, keeping the bytes as they are.
  # A file bigger than the cap comes back with cut_short set: its header
  # still gives the size, but the picture itself is incomplete. Errors come
  # back as RequestError: http_403, network_error, not_image:text/html and
  # so on.
  class ImageFetcher < PageFetcher
    # Full-size museum scans on Wikimedia Commons run past 10 MB.
    MAX_IMAGE_BYTES = 25_000_000
    IMAGE_TYPES = %r{\A\s*image/(jpeg|jpg|png|webp|gif)}i
    EXTENSIONS = { 'jpeg' => 'jpg', 'jpg' => 'jpg', 'png' => 'png', 'webp' => 'webp',
                   'gif' => 'gif' }.freeze

    # File signatures, for servers that send an image with no content type.
    SIGNATURES = { "\x89PNG".b => 'png', "\xFF\xD8\xFF".b => 'jpg', 'GIF8'.b => 'gif' }.freeze
    UNTYPED = ['', 'application/octet-stream', 'binary/octet-stream'].freeze

    Image = Struct.new(:url, :body, :extension, :cut_short, keyword_init: true)

    private

    def page_from(url, response)
      raise RequestError, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

      body = response.body.to_s.b
      extension = extension_for(response['Content-Type'], body)
      raise RequestError, not_image(response['Content-Type']) unless extension

      Image.new(url: url, body: body, extension: extension, cut_short: cut_short?(response))
    end

    def max_bytes = MAX_IMAGE_BYTES

    # True when reading stopped at the size limit, so the body is probably
    # only the start of the file.
    def cut_short?(response)
      response.body.to_s.bytesize >= max_bytes
    end

    # From the content type, or from the file's first bytes when the server
    # named no type.
    def extension_for(content_type, body)
      type = content_type.to_s[IMAGE_TYPES, 1]
      return EXTENSIONS.fetch(type.downcase) if type
      return nil unless UNTYPED.include?(content_type.to_s.split(';').first.to_s.strip.downcase)

      sniff(body)
    end

    def sniff(body)
      return 'webp' if body.start_with?('RIFF'.b) && body.byteslice(8, 4) == 'WEBP'.b

      SIGNATURES.find { |signature, _| body.start_with?(signature) }&.last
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
