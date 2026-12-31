# frozen_string_literal: true

require 'zlib'

# A drawn head-and-shoulders picture for screenshots. It depicts nobody.
module MadeUpPortrait
  WIDTH = 120
  HEIGHT = 150

  def self.png
    rows = (0...HEIGHT).map { |y| "\0".b + (0...WIDTH).map { |x| colour(x, y) }.join }.join
    header = [WIDTH, HEIGHT, 8, 2, 0, 0, 0].pack('N2C5')
    "\x89PNG\r\n\x1a\n".b + chunk('IHDR', header) + chunk('IDAT', Zlib.deflate(rows)) + chunk('IEND', '')
  end

  def self.colour(across, down)
    head = (across - 60)**2 + (down - 62)**2 <= 28**2
    shoulders = ((across - 60)**2 / 52.0**2) + ((down - 150)**2 / 52.0**2) <= 1
    return [94, 104, 117].pack('C3') if head || shoulders

    [221 - (down / 6), 228 - (down / 6), 236 - (down / 6)].pack('C3')
  end

  def self.chunk(type, data)
    body = type.b + data.b
    [data.bytesize].pack('N') + body + [Zlib.crc32(body)].pack('N')
  end
end
