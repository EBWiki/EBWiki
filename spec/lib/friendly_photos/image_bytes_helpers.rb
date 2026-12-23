# frozen_string_literal: true

# The first bytes of small images of a given size, enough for a header
# reader, in each format the photo tools read.
module ImageBytesHelpers
  def png_bytes(width, height)
    "\x89PNG\r\n\x1A\n".b + [13].pack('N') + 'IHDR'.b + [width, height].pack('NN') + "\x08\x02\x00\x00\x00".b
  end

  def gif_bytes(width, height)
    'GIF89a'.b + [width, height].pack('vv') + "\x00\x00\x00".b
  end

  # A JFIF segment first, so the reader has to walk past it to the frame.
  def jpeg_bytes(width, height, frame: 0xC0)
    app0 = "\xFF\xE0".b + [16].pack('n') + "JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00".b
    sof = "\xFF".b + [frame].pack('C') + [17].pack('n') + "\x08".b + [height, width].pack('nn') + ("\x00".b * 10)
    "\xFF\xD8".b + app0 + sof
  end

  def webp_lossy_bytes(width, height)
    'RIFF'.b + [30].pack('V') + 'WEBPVP8 '.b + [18].pack('V') + "\x00\x00\x00\x9D\x01\x2A".b +
      [width, height].pack('vv')
  end

  def webp_lossless_bytes(width, height)
    bits = (width - 1) | ((height - 1) << 14)
    'RIFF'.b + [30].pack('V') + 'WEBPVP8L'.b + [5].pack('V') + "\x2F".b + [bits].pack('V')
  end

  def webp_extended_bytes(width, height)
    side = ->(value) { [value - 1].pack('V').byteslice(0, 3) }
    'RIFF'.b + [30].pack('V') + 'WEBPVP8X'.b + [10].pack('V') + ("\x00".b * 4) + side.call(width) +
      side.call(height)
  end

  # Answers #get(url) with an image body from a table of address => bytes,
  # or raises the RequestError named by an error code.
  class FakeImageFetcher
    Image = Struct.new(:url, :body)

    attr_reader :calls

    def initialize(images = {})
      @images = images
      @calls = []
    end

    def get(url)
      @calls << url
      answer = @images.fetch(url, 'http_404')
      raise FriendlyPhotos::RequestError, answer if answer.is_a?(String) && answer.start_with?('http_', 'network_')

      Image.new(url, answer)
    end
  end
end
