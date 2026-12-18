# frozen_string_literal: true

require_relative 'image_size'

module FriendlyPhotos
  # Reads an image's width and height from the first bytes of the file, for
  # PNG, JPEG, GIF and WebP. Pure Ruby, so nothing needs installing.
  module ImageHeader
    PNG = "\x89PNG\r\n\x1A\n".b
    JPEG = "\xFF\xD8".b
    # JPEG frame markers that carry the size (SOF0-SOF15, less DHT, JPG
    # and DAC, which share the range).
    JPEG_FRAMES = ([*0xC0..0xCF] - [0xC4, 0xC8, 0xCC]).freeze
    # JPEG markers with no length field after them.
    JPEG_STANDALONE = [0x01, *0xD0..0xD9].freeze
    # The three WebP flavours: lossy, lossless and extended.
    WEBP_KINDS = { 'VP8 '.b => :webp_lossy, 'VP8L'.b => :webp_lossless,
                   'VP8X'.b => :webp_extended }.freeze

    module_function

    # An ImageSize, or nil when the bytes aren't a known image or are cut
    # off before the size.
    def read(bytes)
      bytes = bytes.to_s.b
      sides = sides_of(bytes)
      sides && ImageSize.new(*sides)
    rescue ArgumentError
      nil
    end

    def sides_of(bytes)
      if bytes.start_with?(PNG) then png(bytes)
      elsif bytes.start_with?('GIF8'.b) then gif(bytes)
      elsif bytes.start_with?('RIFF'.b) && bytes.byteslice(8, 4) == 'WEBP'.b then webp(bytes)
      elsif bytes.start_with?(JPEG) then jpeg(bytes)
      end
    end

    def png(bytes)
      bytes.byteslice(16, 8)&.unpack('NN')
    end

    def gif(bytes)
      bytes.byteslice(6, 4)&.unpack('vv')
    end

    def webp(bytes)
      kind = WEBP_KINDS[bytes.byteslice(12, 4)]
      kind && send(kind, bytes)
    end

    def webp_lossy(bytes)
      bytes.byteslice(26, 4)&.unpack('vv')&.map { |side| side & 0x3FFF }
    end

    def webp_lossless(bytes)
      bits = bytes.byteslice(21, 4)&.unpack1('V')
      bits && [(bits & 0x3FFF) + 1, ((bits >> 14) & 0x3FFF) + 1]
    end

    def webp_extended(bytes)
      field = bytes.byteslice(24, 6)
      return nil if field.nil? || field.bytesize < 6

      [field.byteslice(0, 3), field.byteslice(3, 3)].map { |side| "#{side}\x00".b.unpack1('V') + 1 }
    end

    # Walks the JPEG segments to the first frame header.
    def jpeg(bytes)
      position = 2
      while position + 9 <= bytes.bytesize
        return nil unless bytes.getbyte(position) == 0xFF

        marker = bytes.getbyte(position + 1)
        return bytes.byteslice(position + 5, 4).unpack('nn').reverse if JPEG_FRAMES.include?(marker)

        position += jpeg_step(bytes, position, marker)
      end
      nil
    end

    def jpeg_step(bytes, position, marker)
      return 1 if marker == 0xFF
      return 2 if JPEG_STANDALONE.include?(marker)

      2 + bytes.byteslice(position + 2, 2).unpack1('n')
    end
  end
end
