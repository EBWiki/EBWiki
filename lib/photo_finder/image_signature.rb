# frozen_string_literal: true

module PhotoFinder
  # Works out an image's type from its first bytes (its file signature).
  #
  # The publisher uses this so it never trusts the remote server's
  # Content-Type header on its own. Only the four types the publisher
  # accepts are recognised. Anything else returns nil.
  #
  #   PhotoFinder::ImageSignature.content_type("\xFF\xD8\xFF\xE0...") # => "image/jpeg"
  #   PhotoFinder::ImageSignature.content_type('<html>')            # => nil
  module ImageSignature
    PNG = "\x89PNG\r\n\x1A\n".b
    JPEG = "\xFF\xD8\xFF".b
    GIF87 = 'GIF87a'.b
    GIF89 = 'GIF89a'.b
    RIFF = 'RIFF'.b
    WEBP = 'WEBP'.b

    module_function

    # Returns the content type the bytes start with, or nil when they are
    # not a JPEG, PNG, GIF or WebP image.
    def content_type(bytes)
      head = bytes.to_s.byteslice(0, 12).to_s.b

      return 'image/png' if head.start_with?(PNG)
      return 'image/jpeg' if head.start_with?(JPEG)
      return 'image/gif' if head.start_with?(GIF87, GIF89)
      return 'image/webp' if webp?(head)

      nil
    end

    def webp?(head)
      head.byteslice(0, 4) == RIFF && head.byteslice(8, 4) == WEBP
    end
  end
end
